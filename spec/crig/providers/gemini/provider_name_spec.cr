require "../../../spec_helper"

# Gemini's provider name (upstream `providers/gemini/completion.rs`'s
# `PROVIDER_NAME`, #2538): the name every descriptor reports, the reasoning
# issuer upstream derives from it, and the `provider` a completion response
# states. Upstream asserts the last two directly
# (`completion/tests.rs::converted.provider == PROVIDER_NAME` and
# `interactions_api/tests.rs::response.provider == PROVIDER_NAME`).
describe "Gemini's provider name (upstream PROVIDER_NAME)" do
  it "is gcp.gemini on the native replay target" do
    Crig::Providers::Gemini::PROVIDER_NAME.should eq("gcp.gemini")
    Crig::Providers::Gemini::GeminiConfig.new("k").interactions("gemini-3-flash-preview").replay_target.provider.should eq(Crig::Providers::Gemini::PROVIDER_NAME)
  end

  it "labels a completion response with it" do
    response = gemini_unary(%({
      "candidates":[{"content":{"parts":[{"text":"hi"}],"role":"model"},"finishReason":"STOP"}]
    }))

    response.provider.should eq(Crig::Providers::Gemini::PROVIDER_NAME)
  end

  it "labels the credential check's descriptor with it" do
    wire = Crig::Providers::Gemini::Wire::VerifyKey.for_client(
      Crig::Providers::Gemini::Client.new("key", "https://generativelanguage.googleapis.com"),
    )

    wire.describe.name.should eq(Crig::Providers::Gemini::PROVIDER_NAME)
  end
end
