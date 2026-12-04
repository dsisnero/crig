require "../../../../spec_helper"

private alias ANC = Crig::Completion
private alias ANW = Crig::Providers::Anthropic::Wire

private def an_body(wire, blocks : Array(ANC::AssistantContent), provider = wire.provider.dialect.name, model = wire.model, params = JSON.parse("{}"), stop = ANC::StopReason.stop)
  origin = ANC::Origin.new("anthropic.messages", provider, model)
  turn = ANC::AssistantMessage.new(blocks, origin, stop)
  request = ANC::Request::CompletionRequest.new(
    chat_history: [ANC::Message.user("q"), ANC::Message.assistant(turn), ANC::Message.user("next")],
    max_tokens: 32, additional_params: params,
  )
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

describe "Messages native request encoding (pinned completion.rs)" do
  it "replays current provider blocks verbatim on every configured dialect" do
    ANW::Dialects.all.each do |dialect|
      wire = Crig::Providers::Anthropic::AnthropicConfig.with_key(dialect, "k").completion("model")
      wire.describe.replay.should_not be_nil
      item = JSON.parse(%({"type":"text","text":"answer","citations":[{"provider":"kept"}]}))
      body = an_body(wire, [ANC::AssistantContent.text("answer").with_native(item)])
      body["messages"][1]["content"][0].should eq(item)
    end
  end

  it "rebuilds edited and foreign blocks and drops failed native items" do
    wire = Crig::Providers::Anthropic::AnthropicConfig.new("k").completion("claude-sonnet-4-6")
    item = JSON.parse(%({"type":"text","text":"before","citations":[]}))
    block = ANC::AssistantContent.text("before").with_native(item)
    text = block.text || raise "text"
    text.text = "after"
    block = ANC::AssistantContent.new(ANC::AssistantContent::Kind::Text, text: text)
    an_body(wire, [block])["messages"][1]["content"][0].should eq(JSON.parse(%({"type":"text","text":"after"})))
    an_body(wire, [block], stop: ANC::StopReason.aborted("failed"))["messages"].as_a.size.should eq(1)
    original = ANC::AssistantContent.text("before").with_native(item)
    [an_body(wire, [original], provider: "other"), an_body(wire, [original], model: "other")].each do |body|
      body["messages"][1]["content"][0].should eq(JSON.parse(%({"type":"text","text":"before"})))
    end
  end

  it "keeps signed thinking, falls back to text without an item and omits redaction" do
    wire = Crig::Providers::Anthropic::AnthropicConfig.new("k").completion("claude-sonnet-4-6")
    item = JSON.parse(%({"type":"thinking","thinking":"plan","signature":"sig"}))
    blocks = [ANC::AssistantContent.reasoning("plan").with_native(item), ANC::AssistantContent.reasoning("plain"), ANC::AssistantContent.new(ANC::AssistantContent::Kind::Reasoning, reasoning: ANC::Reasoning.new("", redacted: true))]
    content = an_body(wire, blocks)["messages"][1]["content"]
    content.should eq(JSON.parse(%([{"type":"thinking","thinking":"plan","signature":"sig"},{"type":"text","text":"plain"}])))
  end

  it "addresses the overridden model and its token default" do
    wire = Crig::Providers::Anthropic::AnthropicConfig.new("k").completion("claude-haiku-4-5")
    request = ANC::Request::CompletionRequest.new(chat_history: [ANC::Message.user("q")], model: "claude-opus-5-5")
    body = JSON.parse(String.new(wire.encode(request, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
    body["model"].as_s.should eq("claude-opus-5-5")
    body["max_tokens"].as_i.should eq(128_000)
    body["thinking"]["block_binding"]["prefix_mismatch_behavior"].as_s.should eq("drop_block")
  end
  it "converts current native blocks and stale canonical fallbacks exactly" do
    wire = Crig::Providers::Anthropic::AnthropicConfig.new("k").completion("claude-sonnet-4-6")
    target = wire.replay_target
    ids = Crig::Providers::Internal::WireIds.for_target(([] of ANC::Message), target, wire.model)
    thinking = JSON.parse(%({"type":"thinking","thinking":"step one","signature":"sig-1"}))
    redacted = JSON.parse(%({"type":"redacted_thinking","data":"redacted block"}))
    call = JSON.parse(%({"type":"tool_use","id":"toolu_1","name":"add","input":{"x":1},"caller":{"type":"direct"}}))
    text = JSON.parse(%({"type":"text","text":"Two.","citations":[{"type":"char_location","cited_text":"2","document_index":0,"start_char_index":0,"end_char_index":1}]}))
    blocks = [
      ANC::AssistantContent.reasoning("step one").with_native(thinking),
      ANC::AssistantContent.new(ANC::AssistantContent::Kind::Reasoning, reasoning: ANC::Reasoning.new("", redacted: true)).with_native(redacted),
      ANC::AssistantContent.tool_call("toolu_1", "add", JSON.parse(%({"x":1}))).with_native(call),
      ANC::AssistantContent.text("Two.").with_native(text),
    ]
    blocks.compact_map { |block| ANW::MessagesContent.assistant(block, target, ids) }.should eq([thinking, redacted, call, text])
    edited = ANC::AssistantContent.text("before").with_native(JSON.parse(%({"type":"text","text":"before","citations":[]})))
    value = edited.text || raise "text"
    value.text = "after"
    edited = ANC::AssistantContent.new(ANC::AssistantContent::Kind::Text, text: value)
    fallback = [ANC::AssistantContent.reasoning("thought"), ANC::AssistantContent.new(ANC::AssistantContent::Kind::Reasoning, reasoning: ANC::Reasoning.new("", redacted: true)), edited]
    fallback.compact_map { |block| ANW::MessagesContent.assistant(block, target, ids) }.should eq(JSON.parse(%([{"type":"text","text":"thought"},{"type":"text","text":"after"}])).as_a)
  end
end
