require "../../../spec_helper"

# Gemini's provider name (upstream `providers/gemini/completion.rs`'s
# `PROVIDER_NAME`, #2538): the name every descriptor reports, the reasoning
# issuer upstream derives from it, and the `provider` a completion response
# states. Upstream asserts the last two directly
# (`completion/tests.rs::converted.provider == PROVIDER_NAME` and
# `interactions_api/tests.rs::response.provider == PROVIDER_NAME`).
describe "Gemini's provider name (upstream PROVIDER_NAME)" do
  it "is gcp.gemini, and the reasoning issuer is that name" do
    Crig::Providers::Gemini::PROVIDER_NAME.should eq("gcp.gemini")
    Crig::Providers::Gemini::ISSUER.should eq(Crig::Providers::Gemini::PROVIDER_NAME)
  end

  it "labels a completion response with it" do
    response = Crig::Providers::Gemini::GenerateContentResponse.from_json(%({
      "candidates":[{"content":{"parts":[{"text":"hi"}],"role":"model"},"finishReason":"STOP"}]
    }))

    response.to_completion_response.provider.should eq(Crig::Providers::Gemini::PROVIDER_NAME)
  end

  it "labels the credential check's descriptor with it" do
    wire = Crig::Providers::Gemini::Wire::VerifyKey.for_client(
      Crig::Providers::Gemini::Client.new("key", "https://generativelanguage.googleapis.com"),
    )

    wire.describe.name.should eq(Crig::Providers::Gemini::PROVIDER_NAME)
  end
end
