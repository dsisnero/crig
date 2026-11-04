require "../spec_helper"

# The error report (ported from `error/tests.rs`, upstream #2582): the wire form
# of a failure, which carries the classification, the retry verdict, the
# provider's reply where there is one, and the structured diagnostic a consumer
# may route on. It must survive JSON unchanged, and what a caller could read off
# the provider error must still be readable after the failure crossed the wire.
private def report_json_of(report : Crig::ErrorReport) : Crig::ErrorReport
  Crig::ErrorReport.from_json(report.to_json)
end

describe Crig::ErrorReport do
  it "round-trips through JSON" do
    report = Crig::ErrorReport.new(Crig::ErrorKind::Other, "slow down")
      .with_retryable(true)
      .with_code("429")
      .with_http_status(429)

    report.to_s.should eq("slow down")
    report_json_of(report).to_json.should eq(report.to_json)
  end

  it "travels with the provider's reply" do
    headers = HTTP::Headers{"retry-after" => "7"}
    error = Crig::ProviderError.preserved(
      Crig::ProviderResponseError.new(status: 429, body: %({"error":"slow down"}))
        .with_provider_request_id("req-9")
        .with_headers(headers),
    )
    report = error.report

    report.kind.should eq(Crig::ErrorKind::ProviderResponse)
    report.provider_response_status.should eq(429)
    report.provider_response_body.should eq(%({"error":"slow down"}))
    report.provider_response_json.try(&.["error"]?).try(&.as_s?).should eq("slow down")
    report.provider_response_headers.try(&.["retry-after"]?).should eq("7")
    report.provider_request_id.should eq("req-9")
    report.retryable.should be_true

    # Through JSON the report keeps the reply's identity and drops its headers,
    # which are the transport's and never the same twice.
    back = report_json_of(report)
    back.provider_response_headers.should be_nil
    back.request_id.should eq("req-9")
    back.provider_response.should_not be_nil
    back.to_json.should eq(
      Crig::ErrorReport.new(Crig::ErrorKind::ProviderResponse, report.message)
        .with_retryable(true)
        .with_http_status(429)
        .with_request_id("req-9")
        .with_provider_response(
          Crig::ProviderResponseError.new(status: 429, body: %({"error":"slow down"}))
            .with_provider_request_id("req-9"),
        ).to_json,
    )

    # A non-success reply the transport rejected carries its status and body the
    # same way; a diagnostic with no provider response carries nothing.
    http = Crig::ProviderError.from_http_response(503, "body").report
    http.provider_response_status.should eq(503)
    http.provider_response_body.should eq("body")

    plain = Crig::ProviderError.provider("oops").report
    plain.provider_response.should be_nil
    plain.provider_response_body.should be_nil
  end

  it "retains structured provider metadata" do
    response = Crig::ProviderResponseError.new(status: 429, body: "retry later")
      .with_provider_request_id("req-retained")
    report = Crig::ProviderError.preserved(response).report

    report.request_id.should eq("req-retained")
    report.provider_response.should eq(response)
    report.retryable.should be_true

    restored = report_json_of(report)
    restored.request_id.should eq(report.request_id)
    restored.provider_response.should_not be_nil
  end

  it "retains a transport rejection's body and headers" do
    report = Crig::ProviderError.http(Crig::HttpClient::Error.stream_ended).report
    report.kind.should eq(Crig::ErrorKind::Http)
    report.http_status.should be_nil
    report.provider_response.should be_nil
    report.retryable.should be_true

    headers = HTTP::Headers{"retry-after" => "7"}
    error = Crig::ProviderError.from_transport_error(
      Crig::HttpClient::Error.invalid_status_code_with_details(503, "temporary outage", headers),
    )
    report = error.report
    report.kind.should eq(Crig::ErrorKind::ProviderResponse)
    response = report.provider_response.should_not be_nil
    response.body.should eq("temporary outage")
    response.headers.try(&.["retry-after"]?).should eq("7")
    response.status.should eq(503)
    report.retryable.should be_true
    report.request_id.should be_nil
  end

  it "carries a structured diagnostic only where one exists" do
    input = Crig::Operation::MalformedToolInput.new("lookup", "call_1", %({"q":), "unexpected end")
    report = Crig::ProviderError.malformed_tool_input(input).report

    JSON.parse(report.to_json)["detail"]?.should_not be_nil
    restored = report_json_of(report)
    restored.detail.should_not be_nil
    restored.detail.try(&.raw).should eq(%({"q":))

    plain = JSON.parse(Crig::ProviderError.provider("oops").report.to_json)
    plain.as_h.has_key?("detail").should be_false
  end

  it "reports whether a report may be retried" do
    Crig::ErrorReport.new(Crig::ErrorKind::Other, "x").retryable?.should be_false
    Crig::ErrorReport.new(Crig::ErrorKind::Other, "x").with_retryable(true).retryable?.should be_true
  end
end
