require "../../spec_helper"

# Status-based credential verification (upstream `operation/verify.rs` and
# `client/verify.rs`, #2538): the request is empty, the reply is whatever the
# endpoint answers, and the status is the verdict. A status-only decoder never
# interprets the body, so a 200 with no body at all still verifies.
private def verify_wire(dialect : Crig::Providers::OpenAI::Wire::Dialect) : Crig::Providers::OpenAI::Wire::Verify
  Crig::Providers::OpenAI::OpenAIConfig.with_key(dialect, "sk-test").verify
end

private def verify_frames(body : String) : Array(Crig::HttpClient::WireFrame)
  return [] of Crig::HttpClient::WireFrame if body.empty?

  [Crig::HttpClient::WireFrame.text(body)]
end

describe Crig::Operation::Verify do
  it "checks the dialect's credential endpoint" do
    encoded = verify_wire(Crig::Providers::OpenAI::Wire::Dialects::OPENAI)
      .encode(nil, Crig::Wire::Mode::Unary)

    encoded.request.method.should eq("GET")
    encoded.request.path.should eq("/v1/models")
    encoded.request.headers["Authorization"].should eq("Bearer sk-test")
    encoded.framing.should eq(Crig::HttpClient::Framing::Whole)
  end

  it "refuses a dialect whose credential check would cost tokens" do
    # Copilot verifies by token exchange, so its dialect states no path.
    error = expect_raises(Crig::EncodeError) do
      verify_wire(Crig::Providers::OpenAI::Wire::Dialects::COPILOT)
        .encode(nil, Crig::Wire::Mode::Unary)
    end

    error.message.not_nil!.should contain("copilot offers no endpoint that checks a credential without consuming tokens")
  end

  it "accepts a body it does not interpret" do
    # Any body is fine: the status already answered the question, so the
    # decoder must not insist on a shape (an empty one included).
    ["", %({"object":"list","data":[]}), "not json at all"].each do |body|
      answer = Crig::Driver::Model.new(
        verify_wire(Crig::Providers::OpenAI::Wire::Dialects::OPENAI),
        WireSpecLocalTransport.new(verify_frames(body)),
      ).call(nil)

      answer.should eq(Crig::Operation::Verified.new)
    end
  end

  # Ported from `operation/verify/tests.rs`'s
  # `a_rejected_verification_keeps_its_reply`: a verify that fails keeps the
  # reply it failed on — status, body, headers — and reads a 401 or 403 as a
  # verdict on the credential instead.
  it "keeps a rejected verification's reply" do
    body = %({"error":{"message":"slow down"}})
    headers = HTTP::Headers{"Retry-After" => "20"}

    # A retryable refusal stays the provider's reply, with its headers.
    {500, 529, 429}.each do |status|
      error = Crig::ProviderError.authentication(
        Crig::ProviderError.from_http_response(status, body).with_response_headers(headers),
      )

      error.preserved_reply?.should be_true
      (error.message || "").should_not contain("invalid authentication")
      error.provider_response_status.should eq(status)
      error.provider_response_body.should eq(body)
      error.provider_response_headers.try(&.["Retry-After"]?).should eq("20")
    end

    # A 401 or 403 is a verdict on the credential, and still keeps the reply.
    {401, 403}.each do |status|
      [
        Crig::ProviderError.from_http_response(status, body),
        Crig::ProviderError.from_transport_error(
          Crig::HttpClient::Error.invalid_status_code_with_details(status, body, headers),
        ),
      ].each do |raw|
        error = Crig::ProviderError.authentication(raw.with_provider_request_id("req_1"))

        (error.message || "").should start_with("invalid authentication")
        error.provider_response_status.should eq(status)
        error.provider_response_body.should eq(body)
        error.provider_request_id.should eq("req_1")
        error.retryable?.should be_false
      end
    end
  end

  it "reports the provider it verified against" do
    verify_wire(Crig::Providers::OpenAI::Wire::Dialects::OPENAI)
      .describe.name.should eq("openai")

    verify_wire(Crig::Providers::OpenAI::Wire::Dialects::GROQ)
      .describe.name.should eq("groq")
  end
end
