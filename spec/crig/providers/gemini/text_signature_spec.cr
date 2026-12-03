require "../../../support/gemini_native"

describe "Gemini native text signatures" do
  it "stores the complete signed text item without a legacy extras sidecar" do
    item = JSON.parse(%({"text":"signed answer","thoughtSignature":"c2ln"}))
    response = GeminiNativeHistory.decode([GeminiNativeHistory.chunk([item], "STOP")])
    text = response.choice.first.text.not_nil!
    text.additional_params.should be_nil
    response.choice.first.native_item.should eq(item)
    saved = GeminiNative::C::Message.from_json(response.message.not_nil!.to_json)
    request = GeminiNative.request
    request.chat_history << saved
    GeminiNative.sent(request)["contents"][1]["parts"][0].should eq(item)
  end

  it "does not replay a signature after canonical text changes or on another model" do
    item = JSON.parse(%({"text":"signed answer","thoughtSignature":"c2ln"}))
    response = GeminiNativeHistory.decode([GeminiNativeHistory.chunk([item], "STOP")])
    request = GeminiNative.request
    request.chat_history << response.message.not_nil!
    GeminiNative.sent(request, GeminiNative.wire("different-model"))["contents"][1]["parts"][0].should eq(JSON.parse(%({"text":"signed answer"})))
    response.choice[0] = GeminiNative::C::AssistantContent.text("edited answer").with_native(item)
    response.choice[0].native_item.should eq(item)
    # Editing a copy of a stored text invalidates the original fingerprint.
    original = GeminiNativeHistory.decode([GeminiNativeHistory.chunk([item], "STOP")]).choice.first
    text = original.text.not_nil!
    text.text = "edited answer"
    edited = GeminiNative::C::AssistantContent.new(GeminiNative::C::AssistantContent::Kind::Text, text: text)
    edited.native_item.should be_nil
  end

  it "keeps signed text out of an OpenAI request" do
    item = JSON.parse(%({"text":"signed answer","thoughtSignature":"c2ln"}))
    response = GeminiNativeHistory.decode([GeminiNativeHistory.chunk([item], "STOP")])
    request = GeminiNative.request
    request.chat_history << response.message.not_nil!
    wire = Crig::Providers::OpenAI::OpenAIConfig.with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "key").chat("gpt-4o")
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes.not_nil!).should_not contain("thoughtSignature")
  end
end
