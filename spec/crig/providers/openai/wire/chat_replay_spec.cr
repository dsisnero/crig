require "../../../../spec_helper"

private alias RC = Crig::Completion
private alias RW = Crig::Providers::OpenAI::Wire

private def replay_chat_wire(model : String = "gpt-4.1-nano")
  chat_wire_config.chat(model)
end

private def replay_chat_tools
  [RC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))]
end

private def replay_chat_turn(content : Array(RC::AssistantContent), model : String = "gpt-4.1-nano", stop : RC::StopReason = RC::StopReason.stop)
  RC::Message.assistant(RC::AssistantMessage.new(content, RC::Origin.new("openai.chat", "openai", model), stop))
end

private def replay_chat_body(history : Array(RC::Message), wire = replay_chat_wire, raw : JSON::Any? = nil)
  request = RC::Request::CompletionRequest.new(chat_history: history + [RC::Message.user("next")], tools: replay_chat_tools, additional_params: raw)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  encoded = wire.encode(prepared, Crig::Wire::Mode::Unary)
  JSON.parse(String.new(encoded.body.bytes || raise "body"))
end

describe "OpenAI Chat target-aware replay" do
  it "attaches its replay policy to direct and routed descriptors" do
    wire = replay_chat_wire
    target = wire.describe.replay || raise "missing replay target"
    target.api.as_str.should eq("openai.chat")
    target.provider.should eq("openai")
    target.model.should eq("gpt-4.1-nano")
    target.call_id_slot.should eq("/id")
    RW::OpenAiWire.of(wire).describe.replay.should_not be_nil
  end

  it "replays same-model provider items through the block door" do
    reasoning = RC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"reasoning":"plan","reasoning_details":[{"signature":"signed"}]})))
    more = RC::AssistantContent.reasoning("more").with_native(JSON.parse(%({"reasoning":"more","reasoning_details":[{"signature":"second"}]})))
    text = RC::AssistantContent.text("answer").with_native(JSON.parse(%({"audio":{"id":"audio_1"}})))
    body = replay_chat_body([RC::Message.user("q"), replay_chat_turn([reasoning, more, text])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer","audio":{"id":"audio_1"},"reasoning":"plan\\nmore","reasoning_details":[{"signature":"signed"},{"signature":"second"}]})))
  end

  it "canonicalizes foreign turns and omits failed turns" do
    reasoning = RC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"reasoning":"plan","reasoning_details":[{"signature":"signed"}]})))
    body = replay_chat_body([
      RC::Message.user("q"), replay_chat_turn([reasoning, RC::AssistantContent.text("answer")], "other"),
      replay_chat_turn([RC::AssistantContent.text("failed")], stop: RC::StopReason.error("refused")),
    ])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"plananswer"})))
    body.to_json.should_not contain("signed")
    body.to_json.should_not contain("failed")
  end

  it "keeps an edited custom call's kind and rebuilds canonical arguments" do
    block = RC::AssistantContent.tool_call("call_c", "lookup", JSON.parse(%({"input":"old"}))).with_native(JSON.parse(%({"id":"call_c","type":"custom","custom":{"name":"lookup","input":"old"}})))
    call = block.tool_call || raise "call"
    call.function = RC::ToolFunction.new("lookup", JSON.parse(%({"input":"new"})))
    edited = RC::AssistantContent.new(RC::AssistantContent::Kind::ToolCall, tool_call: call)
    body = replay_chat_body([RC::Message.user("q"), replay_chat_turn([edited], stop: RC::StopReason.tool_use)])
    body["messages"][1]["tool_calls"][0].should eq(JSON.parse(%({"id":"call_c","type":"custom","custom":{"name":"lookup","input":"new"}})))
  end

  it "normalizes foreign call ids and spells the matching result by identity" do
    id = "call|item"
    call = RC::ToolCall.from_wire(id, RC::ToolFunction.new("lookup", JSON.parse(%({"q":1}))))
    block = RC::AssistantContent.new(RC::AssistantContent::Kind::ToolCall, tool_call: call)
    result = RC::UserContent.new(RC::UserContent::Kind::ToolResult, tool_result: call.result([RC::ToolResultContent.text("found")]))
    body = replay_chat_body([RC::Message.user("q"), replay_chat_turn([block], "foreign", RC::StopReason.tool_use), RC::Message.user([result])])
    body["messages"][1]["tool_calls"][0]["id"].should eq(JSON::Any.new("call_item"))
    body["messages"][2]["tool_call_id"].should eq(JSON::Any.new("call_item"))
    body["messages"][1]["tool_calls"][0]["function"]["arguments"].should eq(JSON::Any.new(%({"q":1})))
  end

  it "keeps only an edited reasoning block's field and drops its signature" do
    block = RC::AssistantContent.reasoning("old").with_native(JSON.parse(%({"reasoning":"old","reasoning_details":[{"signature":"signed"}]})))
    reasoning = block.reasoning || raise "reasoning"
    edited_reasoning = RC::Reasoning.new("new")
    edited_reasoning.native = reasoning.native
    edited = RC::AssistantContent.new(RC::AssistantContent::Kind::Reasoning, reasoning: edited_reasoning)
    body = replay_chat_body([RC::Message.user("q"), replay_chat_turn([edited, RC::AssistantContent.text("answer")])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer","reasoning":"new"})))
  end

  it "downgrades media the requested model or Chat endpoint cannot send" do
    wire = replay_chat_wire("o3-mini")
    history = [RC::Message.user([RC::UserContent.image_url("https://example.invalid/image.png"), RC::UserContent.video_url("https://example.invalid/video.mp4")])]
    body = replay_chat_body(history, wire)
    body.to_json.should contain(RC::History::USER_IMAGE_OMITTED)
    body.to_json.should contain(RC::History::VIDEO_UNSENDABLE)
    body.to_json.should_not contain("image_url")
    body.to_json.should_not contain("video_url")
  end

  it "keeps an empty audio-bearing answer while dropping bare reasoning-only history" do
    text = RC::AssistantContent.text("").with_native(JSON.parse(%({"audio":{"id":"audio_1"}})))
    body = replay_chat_body([RC::Message.user("q"), replay_chat_turn([text]), replay_chat_turn([RC::AssistantContent.reasoning("private")])])
    body["messages"].as_a.size.should eq(3)
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","audio":{"id":"audio_1"}})))
  end

  it "matches the pinned UTF-16 hash vectors and composite-id bound" do
    ids = Crig::Providers::Internal::WireIds
    {"" => "k4n83c7h0j2b", "abc" => "y0biex7f9bbh", "🦀é|id" => "gm4exgd58hic"}.each do |value, expected|
      ids.short_hash(value).should eq(expected)
    end
    ids.legal_call_id("a/🦀 b", 5).should eq("a___b")
    target = replay_chat_wire.describe.replay || raise "target"
    target.normalize_tool_call_id("call_abcdefghijklmnopqrstuvwxyz0123456789|item", "m", nil).should eq("call_abcdefghijklmnopqrstuvwxyz_nh366ush")
    target.normalize_tool_call_id("a" * 50, "m", nil).should eq("a" * 40)
  end

  it "preserves raw precedence, typed tools and system history through the shared body builder" do
    body = replay_chat_body([RC::Message.system("instructions"), RC::Message.user("q")], raw: JSON.parse(%({"temperature":0.7})))
    body["messages"][0].should eq(JSON.parse(%({"role":"system","content":[{"type":"text","text":"instructions"}]})))
    body["temperature"].as_f.should eq(0.7)
    body["tools"][0]["function"]["name"].as_s.should eq("lookup")
  end

  it "exposes adopted targets and gates unadopted history policies" do
    chat_wire_config(provider: "groq").chat("model").describe.replay.should be_a(RW::Chat::ReplayTarget)
    # Every configured Chat dialect speaks the shared replay contract; a
    # legacy rewrite tag no longer withholds it.
    legacy = RW::Chat::Quirks.new(rewrite: RW::Chat::BodyRewrite::GroqCompoundTools)
    chat_wire_config(provider: "groq", quirks: legacy).chat("model").describe.replay.should be_a(RW::Chat::ReplayTarget)
    chat_wire_config(provider: "moonshot", quirks: RW::Chat::Quirks.moonshot).chat("model").describe.replay.should be_a(RW::Chat::ReplayTarget)
    chat_wire_config(provider: "huggingface", quirks: RW::Chat::Quirks.huggingface).chat("model").describe.replay.should be_a(RW::Chat::ReplayTarget)
  end

  it "uses prepared replay through the actual routed unary and streamed drivers" do
    [false, true].each do |streaming|
      wire = RW::OpenAiWire.of(replay_chat_wire)
      frame = %({"id":"reply","object":"chat.completion","model":"reported","choices":[{"index":0,"message":{"role":"assistant","content":"answer"},"finish_reason":"stop"}]})
      model = Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(stream_frames(frame)))
      request = RC::Request::CompletionRequest.new(chat_history: [RC::Message.user("q")], model: "override")
      response = streaming ? model.stream(request).finish : model.call(request)
      response.origin.api.as_str.should eq("openai.chat")
      response.origin.model.should eq("override")
      response.origin.response_model.should eq("reported")
      response.message.try(&.origin).should eq(response.origin)
    end
  end
end
