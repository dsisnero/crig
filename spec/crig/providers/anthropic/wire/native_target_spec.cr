require "../../../../spec_helper"

private alias ATC = Crig::Completion
private alias ATW = Crig::Providers::Anthropic::Wire

private def at_wire(model = "claude-sonnet-4-6")
  Crig::Providers::Anthropic::AnthropicConfig.new("k").completion(model)
end

private def at_sent(wire, history, tools = [] of ATC::ToolDefinition, params = JSON.parse("{}"))
  request = ATC::Request::CompletionRequest.new(chat_history: history, tools: tools, max_tokens: 32, additional_params: params)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

private def at_turn(wire, blocks, context = nil)
  origin = ATC::Origin.new("anthropic.messages", wire.provider.dialect.name, wire.model)
  origin.context = context
  ATC::Message.assistant(ATC::AssistantMessage.new(blocks, origin, ATC::StopReason.stop))
end

describe "Messages target history policy" do
  it "keeps a container and edited call's caller but excludes container from content" do
    wire = at_wire
    native = JSON.parse(%({"type":"tool_use","id":"toolu_1","name":"add","input":{"x":1},"caller":{"type":"code_execution_20250825","tool_id":"srvtoolu_1"}}))
    block = ATC::AssistantContent.tool_call("toolu_1", "add", JSON.parse(%({"x":1}))).with_native(native)
    call = block.tool_call || raise "call"
    call.function = ATC::ToolFunction.new("add", JSON.parse(%({"x":5})))
    block = ATC::AssistantContent.new(ATC::AssistantContent::Kind::ToolCall, tool_call: call)
    container = ATC::AssistantContent.opaque(ATC::Opaque.new(JSON.parse(%({"type":"container","container":{"id":"container_1"}})), true))
    result = ATC::Message.user(ATC::UserContent.new(ATC::UserContent::Kind::ToolResult, tool_result: call.result([ATC::ToolResultContent.text("6")])))
    history = [ATC::Message.user("add"), at_turn(wire, [block, container]), result]
    tools = [ATC::ToolDefinition.new("add", "add", JSON.parse(%({"type":"object"})))]
    body = at_sent(wire, history, tools)
    body["container"].as_s.should eq("container_1")
    sent = body["messages"][1]["content"].as_a
    sent.size.should eq(1)
    sent[0]["input"].should eq(JSON.parse(%({"x":5})))
    sent[0]["caller"].should eq(native["caller"])
    body["messages"][2]["content"][0]["tool_use_id"].should eq(sent[0]["id"])
    at_sent(wire, history, tools, JSON.parse(%({"container":"override"})))["container"].as_s.should eq("override")
  end

  it "normalizes illegal long call IDs and answers with the identical spelling" do
    wire = at_wire
    id = "call /" + "x" * 80
    block = ATC::AssistantContent.tool_call(id, "f", JSON.parse("{}"))
    call = block.tool_call || raise "call"
    result = ATC::Message.user(ATC::UserContent.new(ATC::UserContent::Kind::ToolResult, tool_result: call.error_result([ATC::ToolResultContent.json(JSON.parse(%({"ok":false})))])))
    tools = [ATC::ToolDefinition.new("f", "f", JSON.parse(%({"type":"object"})))]
    body = at_sent(wire, [ATC::Message.user("q"), ATC::Message.assistant(ATC::AssistantMessage.new([block], ATC::Origin.new("anthropic.messages", "other", "other"))), result], tools)
    sent = body["messages"][1]["content"][0]["id"].as_s
    sent.size.should be <= 64
    sent.should match(/\A[a-zA-Z0-9_-]+\z/)
    answer = body["messages"][2]["content"][0]
    answer["tool_use_id"].as_s.should eq(sent)
    answer["is_error"].as_bool.should be_true
    answer["content"][0]["text"].as_s.should eq(%({"ok":false}))
  end

  it "keeps thinking across context changes only when drop_block is active" do
    wire = at_wire("claude-opus-5-5")
    item = JSON.parse(%({"type":"thinking","thinking":"plan","signature":"signed"}))
    block = ATC::AssistantContent.reasoning("plan").with_native(item)
    made = ATC::Request::CompletionRequest.new(chat_history: [ATC::Message.system("before"), ATC::Message.user("q")])
    context = ATC::History.context_of(made, wire.replay_target, wire.model)
    history = [ATC::Message.system("after"), ATC::Message.user("q"), at_turn(wire, [block], context), ATC::Message.user("next")]
    adaptive = at_sent(wire, history)
    adaptive["messages"][1]["content"][0].should eq(item)
    adaptive["thinking"].should eq(JSON.parse(%({"type":"adaptive","block_binding":{"prefix_mismatch_behavior":"drop_block"}})))
    disabled = at_sent(wire, history, params: JSON.parse(%({"thinking":{"type":"disabled"}})))
    disabled["messages"][1]["content"][0].should eq(JSON.parse(%({"type":"text","text":"plan"})))
    disabled["thinking"].should eq(JSON.parse(%({"type":"disabled"})))
  end

  it "uses catalog model and dialect vision policies" do
    at_wire.replay_target.accepts("unknown").user_images?.should be_true
    ATW::Dialects.all.each do |dialect|
      target = Crig::Providers::Anthropic::AnthropicConfig.with_key(dialect, "k").completion("unknown").replay_target
      target.accepts("unknown").assistant_images?.should be_false
      target.accepts("unknown").tools?.should be_true
    end
    target = Crig::Providers::Anthropic::AnthropicConfig.with_key(ATW::Dialects::MOONSHOT, "k").completion("kimi-k2.5").replay_target
    target.accepts("kimi-k2.5").user_images?.should be_true
    target.accepts("kimi-k2").user_images?.should be_false
    target.normalize_tool_call_id("a b/c", "", nil).should eq("a_b_c")
    target.identity(JSON.parse(%({"type":"text","caller":{}}))).should be_empty
    target.hosted_pair(JSON.parse(%({"type":"server_tool_use","id":"srv"}))).should eq({ATC::History::Pairing::Use, "srv"})
    target.hosted_pair(JSON.parse(%({"type":"web_search_tool_result","tool_use_id":"srv"}))).should eq({ATC::History::Pairing::Result, "srv"})
  end

  it "defers misplaced system messages and preserves runs in a valid mid-conversation slot" do
    wire = at_wire("claude-sonnet-5-5")
    history = [ATC::Message.system("lead"), ATC::Message.user("q"), ATC::Message.assistant("a"), ATC::Message.system("later"), ATC::Message.user("next"), ATC::Message.system("also"), ATC::Message.assistant("answer")]
    body = at_sent(wire, history)
    body["system"].should eq(JSON.parse(%([{"type":"text","text":"lead"}])))
    messages = body["messages"].as_a
    messages.map(&.["role"].as_s).should eq(%w[user assistant user system system assistant])
    messages[3]["content"][0]["text"].as_s.should eq("later")
    messages[4]["content"][0]["text"].as_s.should eq("also")
    hoisted = at_sent(at_wire, history)
    hoisted["system"].as_a.map(&.["text"].as_s).should eq(["lead\n\nlater\n\nalso"])
  end
  it "reads context binding under every pinned Claude spelling" do
    target = at_wire.replay_target
    %w[claude-opus-5-5 claude-opus-5-5-20260101 claude-opus-5 claude-fable-5-1 claude-sonnet-5-5 anthropic/claude-opus-5.5 claude-opus-5.5 anthropic.claude-opus-5-5-v1:0 us.anthropic.claude-opus-5-5-20260101-v1:0 us.anthropic.claude-opus-5].each do |model|
      target.binds_context?(model).should be_true
    end
    %w[claude-sonnet-5 claude-haiku-4-5-20251001 us.anthropic.claude-haiku-4-5-20251001-v1:0 gpt-5].each do |model|
      target.binds_context?(model).should be_false
    end
  end
end
