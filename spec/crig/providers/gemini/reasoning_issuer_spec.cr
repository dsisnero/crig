require "../../../support/gemini_native"

describe "Gemini native reasoning provenance" do
  it "stores and replays only the producing route's signed native item" do
    item = JSON.parse(%({"text":"thought","thought":true,"thoughtSignature":"c2ln"}))
    response = GeminiNativeHistory.decode([GeminiNativeHistory.chunk([item], "STOP")])
    response.origin.provider.should eq("gcp.gemini")
    response.origin.api.as_str.should eq("gemini.generate_content")
    saved = GeminiNative::C::Message.from_json(response.message.not_nil!.to_json)
    request = GeminiNative.request
    request.chat_history << saved
    GeminiNative.sent(request)["contents"][1]["parts"][0].should eq(item)
    foreign = GeminiNative.sent(request, GeminiNative.wire("different-model"))["contents"][1]["parts"][0]
    foreign["text"].as_s.should eq("thought")
    foreign["thoughtSignature"]?.should be_nil
  end
end
