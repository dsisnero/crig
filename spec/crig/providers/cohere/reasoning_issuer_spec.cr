require "../../../support/cohere_native"

# Native provenance replaces the retired issuer-filtered typed messages.
describe "Cohere native reasoning provenance" do
  it "attributes decoded thinking to the native API and preserves its item" do
    response = CohereNative.decode([CohereNative.reply(JSON.parse(%({"content":[{"type":"thinking","thinking":"step"}]})))])
    response.origin.provider.should eq("cohere")
    response.origin.api.as_str.should eq("cohere.chat")
    response.choice.first.native_item.should eq(JSON.parse(%({"type":"thinking","thinking":"step"})))
  end

  it "replays current native thinking as thinking" do
    response = CohereNative.decode([CohereNative.reply(JSON.parse(%({"content":[{"type":"thinking","thinking":"step"},{"type":"text","text":"answer"}]})))])
    request = CohereNative.request
    request.chat_history << (response.message || raise "message")
    request.chat_history << Crig::Completion::Message.user("next")
    CohereNative.sent(request)[1]["messages"][1]["content"][0].should eq(JSON.parse(%({"type":"thinking","thinking":"step"})))
  end

  it "rebuilds foreign reasoning from canonical text instead of replaying its provider item" do
    block = Crig::Completion::AssistantContent.reasoning("step").with_native(JSON.parse(%({"type":"thinking","thinking":"step","secret":"foreign"})))
    turn = Crig::Completion::AssistantMessage.new([block], Crig::Completion::Origin.new("anthropic.messages", "anthropic", "claude"))
    request = CohereNative.request
    request.chat_history << Crig::Completion::Message.assistant(turn)
    request.chat_history << Crig::Completion::Message.user("next")
    body = CohereNative.sent(request)[1]
    body.to_json.should_not contain("secret")
    body["messages"].to_json.should contain("step")
  end

  it "keeps an edited native tool plan's kind while rebuilding its text" do
    block = Crig::Completion::AssistantContent.reasoning("old plan").with_native(JSON.parse(%({"type":"tool_plan","tool_plan":"old plan"})))
    reasoning = block.reasoning.should_not be_nil
    reasoning.content.clear
    reasoning.content << Crig::Completion::ReasoningContent.text("new plan")
    edited = Crig::Completion::AssistantContent.new(Crig::Completion::AssistantContent::Kind::Reasoning, reasoning: reasoning)
    call = Crig::Completion::AssistantContent.tool_call("c1", "lookup", JSON.parse("{}"))
    turn = Crig::Completion::AssistantMessage.new([edited, call], Crig::Completion::Origin.new("cohere.chat", "cohere", CohereNative::MODEL))
    target = CohereNative.wire.native_api.replay_target
    ids = Crig::Providers::Internal::WireIds.for_target([Crig::Completion::Message.assistant(turn)], target, CohereNative::MODEL)
    body = Crig::Providers::Cohere::Wire::NativeAssistant.encode(turn, target, ids).should_not be_nil
    body["tool_plan"].as_s.should eq("new plan")
  end
end
