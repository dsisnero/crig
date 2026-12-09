require "../../spec_helper"

# A vector store failure's report (upstream `ErrorReport::from(&VectorStoreError)`,
# `error/tests.rs`): each variant classifies as its own kind, a wrapped
# embedding failure keeps the inner classification, and a store's own reply
# keeps the status, body and headers a caller needs.
private alias StoreError = Crig::VectorStore::VectorStoreError

private class StoreResetError < Exception
  def initialize
    super("socket reset")
  end
end

private class StoreBackendError < Exception
  def initialize
    super("transport backend", StoreResetError.new)
  end
end

private def store_transport(
  status : Int32,
  body : String,
  headers : HTTP::Headers? = nil,
) : Crig::HttpClient::Error
  Crig::HttpClient::Error.invalid_status_code_with_details(status, body, headers)
end

describe "a vector store failure's report" do
  # upstream `retrieval_wrapping_preserves_embedding_error_classification`
  it "keeps a wrapped embedding failure's classification and retryability" do
    {400 => false, 429 => true, 503 => true}.each do |status, retryable|
      inner = Crig::ProviderError.from_http_response(status, "embedding request failed")
      direct = inner.report
      error = StoreError.embedding_error(inner)
      wrapped = error.report

      wrapped.kind.should eq(direct.kind)
      wrapped.http_status.should eq(direct.http_status)
      wrapped.retryable.should eq(retryable), "status #{status}"
      wrapped.message.should eq(error.message.to_s)
      wrapped.source_chain.should_not be_empty
    end
  end

  # upstream `vector_http_reports_preserve_response_details`
  it "preserves a rejected reply's status, body, headers and code" do
    body = " {\n  \"error\": {\"code\": \"quota_exceeded\", \"message\": \"café\"}\n}\n"
    headers = HTTP::Headers{"retry-after" => "7", "x-metadata" => "first"}
    headers.add("x-metadata", "second")
    headers["x-opaque"] = "\u0080"
    headers["x-request-id"] = "not-provider-identified"
    transport = store_transport(429, body, headers)
    error = StoreError.http_error(transport)

    report = error.report
    report.kind.should eq(Crig::ErrorKind::ProviderResponse)
    report.http_status.should eq(429)
    report.provider_response_status.should eq(429)
    report.provider_response_body.should eq(body)
    report.provider_response_headers.should eq(headers)
    report.provider_response_headers.try(&.["x-metadata"]).to_s.should contain("first")
    report.provider_response_headers.try(&.["x-metadata"]).to_s.should contain("second")
    report.code.should eq("quota_exceeded")
    report.retryable.should be_true
    report.refusal.should be_false
    report.provider_request_id.should be_nil
    report.message.should eq(error.message.to_s)
    report.source_chain.should eq([transport.message.to_s])
  end

  # upstream `vector_reply_reports_preserve_machine_codes_and_status_retryability`
  it "classifies every store reply path by status and keeps its machine code" do
    bodies = [
      {"{\"error\":{\"code\":\"quota_exceeded\",\"status\":\"ignored\",\"type\":\"ignored\"}}", "quota_exceeded"},
      {"{\"error\":{\"code\":429,\"status\":\"RESOURCE_EXHAUSTED\"}}", "RESOURCE_EXHAUSTED"},
      {"{\"error\":{\"code\":null,\"type\":\"authentication_error\"}}", "authentication_error"},
      {"{\"error\":{\"code\":\"\",\"status\":\"\",\"type\":\"overloaded_error\"}}", "overloaded_error"},
      {"{\"error\":{\"code\":429}}", nil},
      {"{\"error\":{\"code\":\"\"}}", nil},
      {"{\"error\":\"slow down\"}", nil},
      {" plain text\n", nil},
      {"{malformed", nil},
      {"", nil},
    ]

    {100 => false, 200 => false, 302 => false, 400 => false, 401 => false, 403 => false,
     408 => true, 425 => true, 429 => true, 500 => true, 503 => true, 599 => true,
     600 => false}.each do |status, retryable|
      bodies.each do |(body, code)|
        transport = store_transport(status, body, HTTP::Headers.new)
        transport_chain = [transport.message.to_s]

        [
          {StoreError.external_api_error(status, body), nil, [] of String},
          {StoreError.http_error(transport), HTTP::Headers.new, transport_chain},
        ].each do |(error, headers, chain)|
          report = error.report
          report.kind.should eq(Crig::ErrorKind::ProviderResponse), error.message.to_s
          report.http_status.should eq(status)
          report.provider_response_status.should eq(status)
          report.retryable.should eq(retryable), "status #{status}: #{error.message}"
          report.code.should eq(code), "status #{status} body #{body}: #{error.message}"
          report.provider_response_body.should eq(body)
          report.provider_response_headers.should eq(headers)
          report.refusal.should be_false
          report.provider_request_id.should be_nil
          report.message.should eq(error.message.to_s)
          report.source_chain.should eq(chain)
        end
      end
    end
  end

  # upstream `vector_response_less_transport_reports_preserve_classification_and_sources`
  it "keeps a response-less transport's classification, retryability and sources" do
    [
      {Crig::HttpClient::Error.stream_ended, true, [] of String},
      {Crig::HttpClient::Error.instance(StoreBackendError.new), true, ["transport backend", "socket reset"]},
      {Crig::HttpClient::Error.protocol("bad request"), false, ["bad request"]},
      {Crig::HttpClient::Error.invalid_header_value("bad header"), false, ["bad header"]},
      {Crig::HttpClient::Error.no_headers, false, [] of String},
      {Crig::HttpClient::Error.invalid_content_type("text/html"), false, [] of String},
    ].each do |(transport, retryable, sources)|
      chain = [transport.message.to_s] + sources
      error = StoreError.http_error(transport)
      report = error.report

      report.kind.should eq(Crig::ErrorKind::Http), transport.message.to_s
      report.retryable.should eq(retryable), transport.message.to_s
      report.http_status.should be_nil
      report.provider_response.should be_nil
      report.code.should be_nil
      report.provider_request_id.should be_nil
      report.refusal.should be_false
      report.message.should eq(error.message.to_s)
      report.source_chain.should eq(chain)
    end
  end

  it "classifies the remaining store failures by what failed" do
    {
      StoreError.json_error(Exception.new("bad json"))                          => Crig::ErrorKind::Json,
      StoreError.datastore_error(Exception.new("backend down"))                 => Crig::ErrorKind::Provider,
      StoreError.filter_error(Exception.new("bad filter"))                      => Crig::ErrorKind::Request,
      StoreError.samples_out_of_range(999, 12)                                  => Crig::ErrorKind::Request,
      StoreError.missing_id("doc-1")                                            => Crig::ErrorKind::Response,
      StoreError.new(Crig::VectorStore::VectorStoreError::Kind::Other, "other") => Crig::ErrorKind::Other,
    }.each do |error, kind|
      report = error.report
      report.kind.should eq(kind), error.message.to_s
      report.retryable.should be_false
      report.provider_response.should be_nil
      report.message.should eq(error.message.to_s)
    end
  end
end
