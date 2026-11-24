require "../spec_helper"

# The unified provider-operation error (ported from `error/tests.rs`, upstream
# #2582, #2586): one type classifies every operation's failure, says whether
# the same request may be retried, and preserves a provider's reply — status,
# body, headers and request id — so a caller reads the same facts whichever
# operation failed. The cells are the sign-off tables: the status→retryable
# rows, response-less transport failures, the preserved-reply classifications,
# the request-building failures, and the report goldens the replaced
# per-operation error enums produced.
private def provider_error_headers : HTTP::Headers
  HTTP::Headers{"retry-after" => "7", "x-request-id" => "req_hdr"}
end

private def provider_error_http(status : Int32, body : String = "body") : Crig::ProviderError
  Crig::ProviderError.from_http_response(status, body)
end

private def provider_error_transport_503 : Crig::HttpClient::Error
  Crig::HttpClient::Error.invalid_status_code_with_details(
    503,
    %({"error":{"code":"overloaded","message":"busy"}}),
    provider_error_headers,
  )
end

private def provider_error_url : Crig::ProviderError
  Crig::ProviderError.url("relative URL without a base")
end

# A report shaped as the wire form serializes it: absent optional fields are
# omitted, while `code`, `http_status`, `refusal` and `source_chain` are always
# present.
private def provider_error_report_json(
  kind : String,
  message : String,
  retryable : Bool,
  code : String? = nil,
  http_status : Int32? = nil,
  refusal : Bool = false,
  source_chain : Array(String) = [] of String,
  request_id : String? = nil,
  provider_response : JSON::Any? = nil,
  detail : JSON::Any? = nil,
) : JSON::Any
  JSON.parse(JSON.build do |json|
    json.object do
      json.field "kind", kind
      json.field "message", message
      json.field "retryable", retryable
      json.field "code", code
      json.field "http_status", http_status
      json.field "refusal", refusal
      json.field "source_chain", source_chain
      json.field "request_id", request_id unless request_id.nil?
      json.field "provider_response", provider_response unless provider_response.nil?
      json.field "detail", detail unless detail.nil?
    end
  end)
end

# A preserved reply's wire form: `body`, `provider_request_id` and `status` are
# always present; the optional metadata only when set.
private def provider_error_response_json(
  body : String,
  status : Int32? = nil,
  request_id : String? = nil,
  code : String? = nil,
  refusal : Bool? = nil,
  transient : Bool? = nil,
) : JSON::Any
  JSON.parse(JSON.build do |json|
    json.object do
      json.field "body", body
      json.field "provider_request_id", request_id
      json.field "status", status
      json.field "code", code unless code.nil?
      json.field "refusal", refusal unless refusal.nil?
      json.field "transient", transient unless transient.nil?
    end
  end)
end

describe Crig::ProviderError do
  describe "retry classification" do
    it "decides every status row" do
      # Each row is a sign-off entry: 408/425/429/5xx retry, every other status
      # does not, and a response-less failure decides nothing.
      {
        400 => false, 401 => false, 403 => false, 404 => false, 408 => true,
        409 => false, 422 => false, 425 => true, 429 => true, 500 => true,
        502 => true, 503 => true, 504 => true, 599 => true, 600 => false,
      }.each do |status, expected|
        Crig::ProviderError.retryable_status(status).should eq(expected), "status #{status}"
      end
      Crig::ProviderError.retryable_status(nil).should be_false
    end

    it "reports a transport rejection's status and retryability" do
      report = provider_error_http(429).report
      report.kind.should eq(Crig::ErrorKind::ProviderResponse)
      report.http_status.should eq(429)
      report.retryable.should be_true
      provider_error_http(429).retryable?.should be_true

      report = provider_error_http(400).report
      report.retryable.should be_false
      provider_error_http(400).retryable?.should be_false
    end

    it "classifies response-less transport failures by what they are" do
      transient = [
        Crig::ProviderError.http(Crig::HttpClient::Error.stream_ended),
        Crig::ProviderError.http(Crig::HttpClient::Error.instance(Exception.new("connection reset by peer"))),
      ]
      transient.each do |error|
        error.retryable?.should be_true
        report = error.report
        report.kind.should eq(Crig::ErrorKind::Http)
        report.http_status.should be_nil
        report.retryable.should be_true
      end

      permanent = [
        Crig::ProviderError.http(Crig::HttpClient::Error.no_headers),
        Crig::ProviderError.http(Crig::HttpClient::Error.invalid_content_type("text/html")),
        Crig::ProviderError.http(Crig::HttpClient::Error.invalid_header_value("illegal header value")),
      ]
      permanent.each do |error|
        error.retryable?.should be_false
        error.report.retryable.should be_false
      end

      # A transport error never carries a status: a status-carrying rejection
      # routes to the provider's reply and follows the status table.
      provider_error_http(503).retryable?.should be_true
      # A provider response without a status decides nothing either.
      Crig::ProviderError.from_provider_body("body").retryable?.should be_false
    end

    it "classifies a preserved provider reply by its status" do
      error = Crig::ProviderError.from_http_response(503, "down")
      report = error.report
      report.kind.should eq(Crig::ErrorKind::ProviderResponse)
      report.http_status.should eq(503)
      report.retryable.should be_true
    end

    it "keeps the non-HTTP failures unrereyable and named" do
      [
        {Crig::ProviderError.response("bad"), Crig::ErrorKind::Response},
        {Crig::ProviderError.provider("bad"), Crig::ErrorKind::Provider},
        {provider_error_url, Crig::ErrorKind::Url},
      ].each do |(error, kind)|
        report = error.report
        report.kind.should eq(kind)
        report.retryable.should be_false
        report.message.should eq(error.message.to_s)
      end
    end

    it "treats a truncated reply as retryable and a duplicate call id as not" do
      Crig::ProviderError.truncated.retryable?.should be_true
      Crig::ProviderError.truncated.report.kind.should eq(Crig::ErrorKind::Response)
      Crig::ProviderError.truncated.report.provider_response.should be_nil

      duplicate = Crig::ProviderError.duplicate_call_id("call_1")
      duplicate.retryable?.should be_false
      duplicate.report.kind.should eq(Crig::ErrorKind::Response)
    end

    # An option the wire or model cannot honour is a request failure carrying
    # the refusal (upstream `ProviderError::UnsupportedOption`, v0.44 #2750):
    # upstream's `EncodeError::unsupported` is the only door that builds it.
    it "carries an unsupported option as a request failure" do
      refusal = Crig::Completion::Options::UnsupportedOption.new(
        "cache", "deepseek", "deepseek-v4", "no cache control",
      )
      error = Crig::EncodeError.unsupported(refusal).into_provider_error

      error.kind.should eq(Crig::ErrorKind::Request)
      error.retryable?.should be_false
      error.unsupported_option.should eq(refusal)
      error.message.should eq(
        "RequestError: `cache` is not supported by deepseek model `deepseek-v4`: no cache control",
      )
      report = error.report
      report.kind.should eq(Crig::ErrorKind::Request)
      report.retryable.should be_false
      report.provider_response.should be_nil
    end

    it "names every kind with a stable code" do
      Crig::ErrorKind::Http.code.should eq("http")
      Crig::ErrorKind::Json.code.should eq("json")
      Crig::ErrorKind::Url.code.should eq("url")
      Crig::ErrorKind::Request.code.should eq("request")
      Crig::ErrorKind::Response.code.should eq("response")
      Crig::ErrorKind::Provider.code.should eq("provider")
      Crig::ErrorKind::ProviderResponse.code.should eq("provider_response")
      # The code excludes the payload; a tool report states it beside the kind.
      Crig::ErrorKind::Tool.code.should eq("tool")
      Crig::ErrorKind::MemoryBackend.code.should eq("memory_backend")
      Crig::ErrorKind::MemoryPolicy.code.should eq("memory_policy")
      Crig::ErrorKind::Internal.code.should eq("internal")
      Crig::ErrorKind::Cancelled.code.should eq("cancelled")
      Crig::ErrorKind::Timeout.code.should eq("timeout")
      Crig::ErrorKind::BusClosed.code.should eq("bus_closed")
      Crig::ErrorKind::HandlerUnavailable.code.should eq("handler_unavailable")
      Crig::ErrorKind::Divergence.code.should eq("divergence")
      Crig::ErrorKind::Denied.code.should eq("denied")
      Crig::ErrorKind::Other.code.should eq("other")

      # Every code reads back as the kind it names.
      [
        Crig::ErrorKind::Tool,
        Crig::ErrorKind::MemoryBackend,
        Crig::ErrorKind::MemoryPolicy,
        Crig::ErrorKind::Other,
      ].each do |kind|
        Crig::ErrorKind.from_code(kind.code).should eq(kind)
      end
    end
  end

  describe "verdicts" do
    it "keeps an expired cache's and a rejected credential's reply" do
      expired = Crig::ProviderError.cache_expired(
        "cachedContents/abc",
        Crig::ProviderResponseError.new(status: 404, body: "not found body")
          .with_provider_request_id("req_c"),
      )
      expired.message.to_s.should eq(
        "cached content `cachedContents/abc` is expired or was deleted: not found body"
      )

      rejected = Crig::ProviderError.invalid_authentication(
        Crig::ProviderResponseError.new(status: 401, body: "bad key"),
      )
      rejected.message.to_s.should eq("invalid authentication: status 401 Unauthorized: bad key")

      {expired => 404, rejected => 401}.each do |error, status|
        report = error.report
        report.kind.should eq(Crig::ErrorKind::ProviderResponse)
        report.http_status.should eq(status)
        report.retryable.should be_false
        report.provider_response.should_not be_nil
        error.boundary.should eq(Crig::Observe::AdapterErrorBoundary::ProviderResponse)
      end
      expired.provider_request_id.should eq("req_c")
    end

    it "shapes every request-building failure alike" do
      document = Crig::ProviderError.request(Exception.new("io broke"))
      invalid = Crig::ProviderError.request("bad name")

      document.message.to_s.should eq("RequestError: io broke")
      invalid.message.to_s.should eq("RequestError: bad name")

      [document, invalid].each do |error|
        report = error.report
        report.kind.should eq(Crig::ErrorKind::Request)
        report.retryable.should be_false
        report.source_chain.size.should eq(1)
        error.boundary.should eq(Crig::Observe::AdapterErrorBoundary::Request)
      end
    end

    # upstream `response_shaped_faults_report_the_decode_boundary`
    it "reports the decode boundary for response-shaped faults" do
      [
        Crig::ProviderError.response("openai embedding response omitted required usage"),
        Crig::ProviderError.mismatched_dimensions("llamacpp", 128, 1024),
      ].each do |error|
        error.kind.should eq(Crig::ErrorKind::Response)
        error.boundary.should eq(Crig::Observe::AdapterErrorBoundary::Decode)
      end
    end

    it "keeps a wrapped reason's nested sources, outermost first" do
      inner = Exception.new("document")
      outer = Exception.new("backend failed", cause: inner)
      report = Crig::ProviderError.request(outer).report

      report.source_chain.should eq(["backend failed", "document"])
      report.message.should eq("RequestError: backend failed")
    end

    it "classifies a malformed tool input as a response failure carrying its payload" do
      input = Crig::Operation::MalformedToolInput.new("lookup", "call_1", %({"q":), "unexpected end")
      error = Crig::ProviderError.malformed_tool_input(input)

      error.message.to_s.should eq("tool call `lookup` arrived with malformed JSON input: unexpected end")
      report = error.report
      report.kind.should eq(Crig::ErrorKind::Response)
      report.retryable.should be_false
      detail = report.detail.should_not be_nil
      detail.kind.should eq("malformed_tool_input")
      detail.name.should eq("lookup")
      detail.id.should eq("call_1")
      detail.raw.should eq(%({"q":))
      detail.error.should eq("unexpected end")
    end

    it "reports mismatched embedding dimensions by the declared and returned width" do
      error = Crig::ProviderError.mismatched_dimensions("llamacpp", 128, 1024)

      error.message.to_s.should eq(
        "llamacpp embedding response returned 1024-dimension vectors, but the model was " \
        "created with 128 dimensions; this provider does not resize embeddings"
      )
      error.report.kind.should eq(Crig::ErrorKind::Response)
      error.retryable?.should be_false
    end
  end

  describe "relayed reports" do
    it "keeps the provider's reply it was reported with" do
      report = provider_error_http(503).report
      relayed = Crig::ProviderError.relayed(report)

      relayed.provider_response.should eq(report.provider_response)
      relayed.provider_response_body.should eq("body")
      relayed.provider_response_status.should eq(503)
      relayed.kind.should eq(Crig::ErrorKind::ProviderResponse)
      relayed.retryable?.should be_true
      relayed.report.should eq(report)
    end

    it "takes the transport's request id and headers" do
      report = Crig::ErrorReport.new(Crig::ErrorKind::ProviderResponse, "relayed")
        .with_provider_response(Crig::ProviderResponseError.new(status: 503, body: "down"))
      filled = Crig::ProviderError.relayed(report)
        .with_provider_request_id("req_relayed")
        .with_response_headers(HTTP::Headers{"retry-after" => "7"})

      filled.provider_request_id.should eq("req_relayed")
      filled.provider_response_headers.try(&.["retry-after"]?).should eq("7")
      # The report restates what it read, so the fill reaches both.
      filled.report.request_id.should eq("req_relayed")
      filled.report.http_status.should eq(503)
    end

    it "takes the transport's status and code" do
      report = Crig::ErrorReport.new(Crig::ErrorKind::ProviderResponse, "relayed")
        .with_provider_response(Crig::ProviderResponseError.without_status("busy"))
      filled = Crig::ProviderError.relayed(report)
        .with_provider_status(503)
        .with_provider_code("overloaded")

      filled.report.http_status.should eq(503)
      filled.report.code.should eq("overloaded")
      # The report keeps the verdict its origin decided.
      filled.retryable?.should be_false
    end
  end

  describe "reports" do
    it "reports the rows the replaced per-operation error enums reported" do
      json_error =
        begin
          JSON.parse("{")
          raise "expected malformed JSON"
        rescue ex : JSON::ParseException
          ex
        end

      # Every former per-operation enum (completion, embedding, rerank,
      # transcription, image, audio, cached content) produced identical reports
      # for identical inputs, so each shared case is one row.
      rows = [
        {
          "HttpError(StreamEnded)",
          Crig::ProviderError.http(Crig::HttpClient::Error.stream_ended),
          provider_error_report_json(
            "http", "HttpError: Stream ended", retryable: true),
          Crig::Observe::AdapterErrorBoundary::Transport,
        },
        {
          "HttpError(Instance)",
          Crig::ProviderError.http(Crig::HttpClient::Error.instance(Exception.new("conn reset"))),
          provider_error_report_json(
            "http", "HttpError: Http client error: conn reset", retryable: true),
          Crig::Observe::AdapterErrorBoundary::Unknown,
        },
        {
          "HttpError(NoHeaders)",
          Crig::ProviderError.http(Crig::HttpClient::Error.no_headers),
          provider_error_report_json(
            "http", "HttpError: Request in error state, cannot access headers", retryable: false),
          Crig::Observe::AdapterErrorBoundary::Request,
        },
        {
          "JsonError",
          Crig::ProviderError.json(json_error),
          provider_error_report_json(
            "json", "JsonError: #{json_error.message}", retryable: false,
            source_chain: [json_error.message.to_s],
          ),
          Crig::Observe::AdapterErrorBoundary::Decode,
        },
        {
          "ResponseError",
          Crig::ProviderError.response("bad shape"),
          provider_error_report_json("response", "ResponseError: bad shape", retryable: false),
          Crig::Observe::AdapterErrorBoundary::Decode,
        },
        {
          "ProviderError",
          Crig::ProviderError.provider("provider said no"),
          provider_error_report_json("provider", "ProviderError: provider said no", retryable: false),
          Crig::Observe::AdapterErrorBoundary::ProviderResponse,
        },
        {
          "UrlError",
          provider_error_url,
          provider_error_report_json(
            "url", "UrlError: relative URL without a base", retryable: false,
            source_chain: ["relative URL without a base"],
          ),
          Crig::Observe::AdapterErrorBoundary::Request,
        },
        {
          "RequestError",
          Crig::ProviderError.request(Exception.new("io broke")),
          provider_error_report_json(
            "request", "RequestError: io broke", retryable: false,
            source_chain: ["io broke"],
          ),
          Crig::Observe::AdapterErrorBoundary::Request,
        },
        {
          "from_http_response(429)+id+headers",
          provider_error_http(429, %({"error":{"type":"rate_limit"}}))
            .with_provider_request_id("req_1")
            .with_response_headers(provider_error_headers),
          provider_error_report_json(
            "provider_response",
            %(ProviderResponseError: status 429 Too Many Requests: {"error":{"type":"rate_limit"}} (request id: req_1)),
            retryable: true, code: "rate_limit", http_status: 429, request_id: "req_1",
            provider_response: provider_error_response_json(
              %({"error":{"type":"rate_limit"}}), status: 429, request_id: "req_1"),
          ),
          Crig::Observe::AdapterErrorBoundary::ProviderResponse,
        },
        {
          "from_http_response(400)",
          provider_error_http(400, "plain body"),
          provider_error_report_json(
            "provider_response", "ProviderResponseError: status 400 Bad Request: plain body",
            retryable: false, http_status: 400,
            provider_response: provider_error_response_json("plain body", status: 400),
          ),
          Crig::Observe::AdapterErrorBoundary::ProviderResponse,
        },
        {
          "from_transport_error(503)",
          Crig::ProviderError.from_transport_error(provider_error_transport_503),
          provider_error_report_json(
            "provider_response",
            %(ProviderResponseError: status 503 Service Unavailable: {"error":{"code":"overloaded","message":"busy"}}),
            retryable: true, code: "overloaded", http_status: 503,
            provider_response: provider_error_response_json(
              %({"error":{"code":"overloaded","message":"busy"}}), status: 503),
          ),
          Crig::Observe::AdapterErrorBoundary::ProviderResponse,
        },
        {
          "from_provider_body+refusal",
          Crig::ProviderError.preserved(
            Crig::ProviderResponseError.without_status(%({"error":{"code":"content_filter"}}))
              .with_refusal(true)
              .with_code("REFUSED"),
          ),
          provider_error_report_json(
            "provider_response", %(ProviderResponseError: {"error":{"code":"content_filter"}}),
            retryable: false, refusal: true, code: "REFUSED",
            provider_response: provider_error_response_json(
              %({"error":{"code":"content_filter"}}), code: "REFUSED", refusal: true),
          ),
          Crig::Observe::AdapterErrorBoundary::ProviderResponse,
        },
        {
          "from_provider_body+transient",
          Crig::ProviderError.from_provider_body("sdk said busy").with_transient(true),
          provider_error_report_json(
            "provider_response", "ProviderResponseError: sdk said busy", retryable: true,
            provider_response: provider_error_response_json("sdk said busy", transient: true),
          ),
          Crig::Observe::AdapterErrorBoundary::ProviderResponse,
        },
      ]

      rows.each do |(name, error, expected, boundary)|
        JSON.parse(error.report.to_json).should eq(expected), name
        error.boundary.should eq(boundary), name
      end
    end

    it "serializes a preserved reply's status, body and metadata" do
      error = provider_error_http(429, %({"error":{"type":"rate_limit"}}))
        .with_provider_request_id("req_1")
        .with_response_headers(provider_error_headers)

      report = error.report
      report.kind.should eq(Crig::ErrorKind::ProviderResponse)
      report.code.should eq("rate_limit")
      report.request_id.should eq("req_1")
      report.message.should eq(
        %(ProviderResponseError: status 429 Too Many Requests: {"error":{"type":"rate_limit"}} (request id: req_1))
      )
      # Headers are the transport's, so they never serialize with the report.
      JSON.parse(report.to_json)["provider_response"].as_h.has_key?("headers").should be_false
      report.provider_response_headers.try(&.["retry-after"]?).should eq("7")
    end
  end
end
