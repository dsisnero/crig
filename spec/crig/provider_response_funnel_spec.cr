require "../spec_helper"

private def assert_provider_response_metadata(error : T, body : String) : Nil forall T
  error.provider_response_status.should eq(429)
  error.provider_response_body.should eq(body)
  error.provider_request_id.should eq("req_abc")
  error.provider_response_headers.not_nil!["Retry-After"].should eq("20")
end

describe "provider response error funnel" do
  it "preserves request ID and headers on a metadata-aware non-success completion error" do
    headers = HTTP::Headers{"Retry-After" => "20", "x-ratelimit-remaining" => "0"}

    error = Crig::Completion::CompletionError
      .from_http_response_with_request_id(429, %({"error":"slow down"}), "req_abc")
      .with_response_headers(headers)

    error.kind.provider_response?.should be_true
    error.provider_response_status.should eq(429)
    error.provider_response_body.should eq(%({"error":"slow down"}))
    error.provider_request_id.should eq("req_abc")
    error.provider_response_headers.not_nil!["Retry-After"].should eq("20")
    error.message.not_nil!.should contain("request id: req_abc")
  end

  it "keeps the first captured headers and leaves a slotless error unchanged" do
    first_headers = HTTP::Headers{"Retry-After" => "20"}
    later_headers = HTTP::Headers{"Retry-After" => "999"}

    captured = Crig::Completion::CompletionError
      .from_http_response(429, "slow down")
      .with_response_headers(first_headers)
      .with_response_headers(later_headers)

    captured.kind.http_error?.should be_true
    captured.provider_response_headers.not_nil!["Retry-After"].should eq("20")

    diagnostic = Crig::Completion::CompletionError.provider_error("generated")
    diagnostic.with_response_headers(first_headers).should be(diagnostic)
  end

  it "distinguishes an empty provider body from invalid JSON" do
    Crig::Completion::CompletionError.from_provider_body("").provider_response_json.should be_nil

    invalid = Crig::Completion::CompletionError.from_provider_body("not json")
    expect_raises(JSON::ParseException) { invalid.provider_response_json }
  end

  it "keeps the upstream display shapes for transport and request-ID errors" do
    with_id = Crig::Completion::CompletionError
      .from_http_response_with_request_id(404, %({"error":"nope"}), "req_abc")
    with_id.message.should eq(%(ProviderResponseError: status 404 Not Found: {"error":"nope"} (request id: req_abc)))

    without_id = Crig::Completion::CompletionError
      .from_http_response_with_request_id(404, %({"error":"nope"}), nil)
    without_id.message.should eq(%(ProviderResponseError: status 404 Not Found: {"error":"nope"}))

    contract_less = Crig::Completion::CompletionError.from_http_response(404, %({"error":"nope"}))
    contract_less.message.should eq(%(HttpError: Invalid status code 404 Not Found with message: {"error":"nope"}))
  end

  it "keeps metadata-aware classification when the provider omits its request ID" do
    error = Crig::Completion::CompletionError.from_http_response_with_request_id(400, "bad", nil)

    error.kind.provider_response?.should be_true
    error.provider_request_id.should be_nil
    error.message.not_nil!.should_not contain("request id")
  end

  it "applies the metadata-aware funnel uniformly across capability errors" do
    headers = HTTP::Headers{"Retry-After" => "20"}
    body = %({"error":"slow down"})

    assert_provider_response_metadata(Crig::Embeddings::EmbeddingError.from_http_response_with_request_id(429, body, "req_abc").with_response_headers(headers), body)
    assert_provider_response_metadata(Crig::RerankError.from_http_response_with_request_id(429, body, "req_abc").with_response_headers(headers), body)
    assert_provider_response_metadata(Crig::Client::VerifyError.from_http_response_with_request_id(429, body, "req_abc").with_response_headers(headers), body)
    assert_provider_response_metadata(Crig::ImageGenerationError.from_http_response_with_request_id(429, body, "req_abc").with_response_headers(headers), body)
    assert_provider_response_metadata(Crig::AudioGenerationError.from_http_response_with_request_id(429, body, "req_abc").with_response_headers(headers), body)
    assert_provider_response_metadata(Crig::TranscriptionError.from_http_response_with_request_id(429, body, "req_abc").with_response_headers(headers), body)
  end
end
