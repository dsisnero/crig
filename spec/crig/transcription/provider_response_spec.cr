require "../../spec_helper"

# Ports upstream `transcription/provider_response_tests.rs`: the unified
# `ProviderError` answers the provider-response helpers for the shapes a
# transcription endpoint can fail with — a preserved body with or without a
# status, a transport rejection with its status, and variants that carry no
# reply at all.
describe "transcription provider-response helpers" do
  it "keeps a preserved JSON body and reports it as JSON" do
    body = %({"error":{"message":"rate limited"}})
    error = Crig::ProviderError.from_provider_body(body)

    error.provider_response_body.should eq(body)
    error.provider_response_status.should be_nil
    error.provider_response_json.should eq(JSON.parse(body))
  end

  it "keeps a transport rejection's status, body and JSON" do
    body = %({"error":{"message":"bad request"}})
    error = Crig::ProviderError.from_transport_error(
      Crig::HttpClient::Error.invalid_status_code_with_details(400, body, HTTP::Headers.new),
    )

    error.provider_response_body.should eq(body)
    error.provider_response_status.should eq(400)
    error.provider_response_json.should eq(JSON.parse(body))
  end

  it "keeps a preserved plain-text body and refuses to parse it" do
    error = Crig::ProviderError.from_provider_body("not json")

    error.provider_response_body.should eq("not json")
    expect_raises(JSON::ParseException) { error.provider_response_json }
  end

  it "reports no reply for a provider diagnostic" do
    error = Crig::ProviderError.provider("internal diagnostic")

    error.provider_response_body.should be_nil
    error.provider_response_status.should be_nil
    error.provider_response_json.should be_nil
  end

  it "reports no reply for an unrelated variant" do
    error = Crig::ProviderError.response("parse failed")

    error.provider_response_body.should be_nil
    error.provider_response_status.should be_nil
    error.provider_response_json.should be_nil
  end
end
