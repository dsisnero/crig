require "../../spec_helper"

# Credential verification reads a 401 or 403 reply as a verdict on the
# credential rather than as a provider failure (ported from
# `client/verify/tests.rs`, upstream #2582): the model's `verify` keeps the
# reply the driver stamped onto it, so a caller can retry on the server's
# schedule, and only a 401/403 changes what the failure *is*.
private def verify_openai_wire : Crig::Providers::OpenAI::Wire::Verify
  Crig::Providers::OpenAI::OpenAIConfig
    .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "sk-test")
    .verify
end

private def verify_failing_model(
  error : Exception,
) : Crig::Driver::Model(
  Crig::Providers::OpenAI::Wire::Verify,
  WireSpecFailingTransport,
)
  Crig::Driver::Model.new(verify_openai_wire, WireSpecFailingTransport.new(error))
end

private def verify_headers : HTTP::Headers
  HTTP::Headers{"retry-after" => "20"}
end

describe "credential verification (upstream #2582)" do
  describe Crig::ProviderError do
    it "keeps a rejected verification's reply when the status is not a verdict" do
      body = %({"error":{"message":"slow down"}})

      [500, 529, 429].each do |status|
        error = Crig::ProviderError.authentication(
          Crig::ProviderError.from_http_response(status, body)
            .with_response_headers(verify_headers),
        )

        error.preserved_reply?.should be_true
        error.provider_response_status.should eq(status)
        error.provider_response_body.should eq(body)
        error.provider_response_headers.try(&.["retry-after"]?).should eq("20")
      end
    end

    it "reads a 401 or 403 as a verdict on the credential, keeping its reply" do
      body = %({"error":{"message":"bad key"}})

      [401, 403].each do |status|
        [
          Crig::ProviderError.from_http_response(status, body),
          Crig::ProviderError.from_transport_error(
            Crig::HttpClient::Error.invalid_status_code_with_details(status, body, verify_headers),
          ),
        ].each do |error|
          verdict = Crig::ProviderError.authentication(error.with_provider_request_id("req_1"))

          verdict.preserved_reply?.should be_false
          verdict.kind.should eq(Crig::ErrorKind::ProviderResponse)
          verdict.message.to_s.should start_with("invalid authentication:")
          verdict.provider_response_status.should eq(status)
          verdict.provider_response_body.should eq(body)
          verdict.provider_request_id.should eq("req_1")
          verdict.retryable?.should be_false
        end
      end
    end

    it "leaves every other verification failure unchanged" do
      json_error =
        begin
          JSON.parse("{")
          raise "expected malformed JSON"
        rescue ex : JSON::ParseException
          ex
        end

      [
        Crig::ProviderError.http(Crig::HttpClient::Error.stream_ended),
        Crig::ProviderError.json(json_error),
        Crig::ProviderError.response("verify reply carried no payload"),
      ].each do |error|
        kind = error.kind
        Crig::ProviderError.authentication(error).kind.should eq(kind)
        Crig::ProviderError.authentication(error).preserved_reply?.should be_false
      end
    end
  end

  describe Crig::Driver::Model do
    it "reports a refused credential as the credential's verdict" do
      error = expect_raises(Crig::ProviderError) do
        verify_failing_model(
          Crig::ProviderError.from_http_response(401, "bad key")
            .with_provider_request_id("req_verify"),
        ).verify
      end

      error.message.to_s.should start_with("invalid authentication:")
      error.kind.should eq(Crig::ErrorKind::ProviderResponse)
      error.provider_response_status.should eq(401)
      error.provider_response_body.should eq("bad key")
      error.provider_request_id.should eq("req_verify")
      error.retryable?.should be_false
    end

    it "keeps a server failure's reply and its retry verdict" do
      error = expect_raises(Crig::ProviderError) do
        verify_failing_model(
          Crig::ProviderError.from_http_response(503, "overloaded")
            .with_response_headers(verify_headers),
        ).verify
      end

      error.message.to_s.should start_with("ProviderResponseError:")
      error.preserved_reply?.should be_true
      error.provider_response_status.should eq(503)
      error.provider_response_headers.try(&.["retry-after"]?).should eq("20")
      error.retryable?.should be_true
    end

    # Upstream's `?` on `Wire::encode`: the encode failure becomes the
    # operation's request failure, not a separate error family.
    it "reports a dialect that cannot verify as a request failure" do
      model = Crig::Driver::Model.new(
        Crig::Providers::OpenAI::OpenAIConfig
          .with_key(Crig::Providers::OpenAI::Wire::Dialects::COPILOT, "sk-test")
          .verify,
        WireSpecCountingTransport.new,
      )

      error = expect_raises(Crig::ProviderError) do
        model.verify
      end

      error.kind.should eq(Crig::ErrorKind::Request)
      error.message.to_s.should contain(
        "offers no endpoint that checks a credential without consuming tokens"
      )
      error.retryable?.should be_false
    end

    it "returns the unit the status stands for when the credential is accepted" do
      model = Crig::Driver::Model.new(
        verify_openai_wire,
        WireSpecLocalTransport.new([Crig::HttpClient::WireFrame.text(%({"object":"list","data":[]}))]),
      )

      model.verify.should be_nil
    end
  end
end
