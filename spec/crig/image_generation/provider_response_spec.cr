require "../../spec_helper"

# Ports upstream `image_generation/provider_response_tests.rs`: the unified
# `ProviderError` answers the provider-response helpers for the shapes an image
# endpoint can fail with — a preserved body with or without a status, and
# variants that carry no reply at all.
describe "image-generation provider-response helpers" do
  it "keeps a preserved JSON body and reports it as JSON" do
    body = %({"error":{"message":"content policy"}})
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
