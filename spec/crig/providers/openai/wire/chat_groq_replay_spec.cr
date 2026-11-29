require "../../../../spec_helper"

private alias GqRC = Crig::Completion
private alias GqRW = Crig::Providers::OpenAI::Wire

private GROQ_REPLAY_MODEL = "llama-3.3-70b-versatile"

private def groq_replay_config
  Crig::Providers::OpenAI::OpenAIConfig.with_key(GqRW::Dialects::GROQ, "groq-key")
end

private def groq_replay_turn(content : Array(GqRC::AssistantContent), provider : String = "groq", model : String = GROQ_REPLAY_MODEL, stop : GqRC::StopReason = GqRC::StopReason.stop)
  GqRC::Message.assistant(GqRC::AssistantMessage.new(content, GqRC::Origin.new("openai.chat", provider, model), stop))
end

private def groq_replay_text
  GqRC::AssistantContent.text("answer").with_native(JSON.parse(%({"vendor":"kept"})))
end

private def groq_replay_body(
  history : Array(GqRC::Message),
  model : String = GROQ_REPLAY_MODEL,
  tools = [] of GqRC::ToolDefinition,
  choice : GqRC::ToolChoice? = nil,
  additional : JSON::Any? = nil,
) : JSON::Any
  wire = groq_replay_config.chat(model)
  request = GqRC::Request::CompletionRequest.new(chat_history: history, tools: tools, tool_choice: choice, additional_params: additional)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

describe "Groq Chat target-aware replay" do
  it "attaches the shared target on configured and routed descriptors and keeps its route" do
    config = groq_replay_config
    [config.chat(GROQ_REPLAY_MODEL).describe, config.completion(GROQ_REPLAY_MODEL).describe].each do |descriptor|
      target = descriptor.replay || raise "missing replay target"
      target.should be_a(GqRW::Chat::ReplayTarget)
      target.api.as_str.should eq("openai.chat")
      target.provider.should eq("groq")
      target.model.should eq(GROQ_REPLAY_MODEL)
      target.accepts(GROQ_REPLAY_MODEL).tools?.should be_true
    end
    wire = config.chat(GROQ_REPLAY_MODEL)
    wire.quirks.rewrite.none?.should be_true
    wire.quirks.emits_complete_single_chunk_tool_calls?.should be_false
    request = GqRC::Request::CompletionRequest.new(chat_history: [GqRC::Message.user("q")])
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    payload = wire.encode(prepared, Crig::Wire::Mode::Unary)
    payload.request.resource.should eq("/openai/v1/chat/completions")
    payload.request.headers["Authorization"].should eq("Bearer groq-key")
  end

  it "replays own native fields while canonicalizing foreign and omitting failed turns" do
    own = groq_replay_turn([groq_replay_text])
    body = groq_replay_body([GqRC::Message.user("q"), own])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer","vendor":"kept"})))
    foreign = groq_replay_turn([groq_replay_text], provider: "other")
    failed = groq_replay_turn([GqRC::AssistantContent.text("failed")], stop: GqRC::StopReason.error("refused"))
    body = groq_replay_body([GqRC::Message.user("q"), foreign, failed])
    body["messages"].as_a.size.should eq(2)
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer"})))
  end

  it "rebuilds stale text without its old native fields" do
    original = groq_replay_text.text || raise "text"
    edited = GqRC::Text.new("edited")
    edited.native = original.native
    block = GqRC::AssistantContent.new(GqRC::AssistantContent::Kind::Text, text: edited)
    body = groq_replay_body([GqRC::Message.user("q"), groq_replay_turn([block])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"edited"})))
  end

  it "preserves native reasoning fields and opaque content parts" do
    reasoning = GqRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"reasoning_content":"plan","reasoning_details":[{"id":"signed"}]})))
    item = JSON.parse(%({"type":"future_part","payload":{"signed":"kept"}}))
    opaque = GqRC::AssistantContent.opaque(GqRC::Opaque.new(item, replay: true))
    body = groq_replay_body([GqRC::Message.user("q"), groq_replay_turn([reasoning, opaque, GqRC::AssistantContent.text("answer")])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":[{"type":"future_part","payload":{"signed":"kept"}},{"type":"text","text":"answer"}],"reasoning_content":"plan","reasoning_details":[{"id":"signed"}]})))
  end

  it "rebuilds stale reasoning without signed native details" do
    original = GqRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"reasoning_content":"plan","reasoning_details":[{"id":"signed"}]}))).reasoning || raise "reasoning"
    edited = GqRC::Reasoning.new("edited")
    edited.native = original.native
    block = GqRC::AssistantContent.new(GqRC::AssistantContent::Kind::Reasoning, reasoning: edited)
    body = groq_replay_body([GqRC::Message.user("q"), groq_replay_turn([block, GqRC::AssistantContent.text("answer")])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer","reasoning_content":"edited"})))
  end

  it "leaves raw merged roles fields empty turns and content arrays unchanged" do
    messages = JSON.parse(%([
      {"role":"assistant","content":"","reasoning_content":"kept","tool_calls":[{"id":"raw"}],"name":"empty"},
      {"role":"tool","tool_call_id":"raw","content":"result"},
      {"role":"assistant","content":[{"type":"text","text":"first"},{"type":"text","text":"second"}]},
      {"role":"assistant","content":[],"vendor":"kept"},
      {"role":"system","content":{"type":"text","text":"later"}}
    ]))
    body = groq_replay_body([GqRC::Message.user("q")], additional: JSON.parse(%({"messages":#{messages.to_json},"temperature":0.25})))
    body["messages"].should eq(messages)
    body["temperature"].as_f.should eq(0.25)
  end

  it "pairs canonical tool calls and results by their sanitized identity" do
    block = GqRC::AssistantContent.tool_call("call_a|item_b", "lookup", JSON.parse(%({"q":1})))
    call = block.tool_call || raise "call"
    result = GqRC::UserContent.new(GqRC::UserContent::Kind::ToolResult, tool_result: call.result([GqRC::ToolResultContent.text("found")]))
    body = groq_replay_body([GqRC::Message.user("q"), groq_replay_turn([block], provider: "other"), GqRC::Message.user([result])], tools: [GqRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))])
    body["messages"][1]["tool_calls"][0]["id"].as_s.should eq("call_a_item_b")
    body["messages"][2]["tool_call_id"].as_s.should eq("call_a_item_b")
    body["messages"][2]["content"].as_s.should eq("found")
  end

  it "appends raw tools unchanged after typed tools without compound folding" do
    tools = [GqRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))]
    raw = JSON.parse(%({"tools":[{"type":"browser_search"},{"type":"function","function":{"name":"raw","parameters":{},"vendor":"kept"}},{"type":"browser_search"}],"compound_custom":{"enabled_tools":[{"type":"other"}]}}))
    original = raw.to_json
    body = groq_replay_body([GqRC::Message.user("q")], tools: tools, choice: GqRC::ToolChoice.required, additional: raw)
    body["tools"].as_a.size.should eq(4)
    body["tools"][0]["function"]["name"].as_s.should eq("lookup")
    body["tools"].as_a[1..].should eq(raw["tools"].as_a)
    body["tool_choice"].as_s.should eq("required")
    body["compound_custom"].should eq(raw["compound_custom"])
    raw.to_json.should eq(original)
  end

  it "retains choices for raw-only tools and omits an empty raw tools array" do
    body = groq_replay_body([GqRC::Message.user("q")], choice: GqRC::ToolChoice.required, additional: JSON.parse(%({"tools":[{"type":"browser_search"}]})))
    body["tool_choice"].as_s.should eq("required")
    body["tools"].should eq(JSON.parse(%([{"type":"browser_search"}])))
    body.as_h.has_key?("compound_custom").should be_false
    [%({"tools":[]}), %({"tools":null})].each do |params|
      body = groq_replay_body([GqRC::Message.user("q")], choice: GqRC::ToolChoice.required, additional: JSON.parse(params))
      body.as_h.has_key?("tools").should be_false
      body.as_h.has_key?("tool_choice").should be_false
    end
  end

  it "defers structured output beside raw tools until a result exists" do
    wire = groq_replay_config.chat(GROQ_REPLAY_MODEL)
    request = GqRC::Request::CompletionRequest.new(chat_history: [GqRC::Message.user("q")], output_schema: JSON.parse(%({"type":"object","properties":{}})), additional_params: JSON.parse(%({"tools":[{"type":"browser_search"}]})))
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    body = JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
    body.as_h.has_key?("response_format").should be_false
  end

  it "uses catalog image support and unlisted-model fallback while carrying supported media" do
    image = GqRC::UserContent.image_url("https://example.invalid/a.png", detail: GqRC::ImageDetail::High)
    body = groq_replay_body([GqRC::Message.user([image])], model: "unlisted-llama-4-vision")
    body["messages"][0]["content"][0]["image_url"].should eq(JSON.parse(%({"url":"https://example.invalid/a.png","detail":"high"})))
    body = groq_replay_body([GqRC::Message.user([image])])
    body.to_json.should contain(GqRC::History::USER_IMAGE_OMITTED)
    body.to_json.should_not contain("image_url")
    body = groq_replay_body([GqRC::Message.user([
      GqRC::UserContent.audio_base64("AAAA", GqRC::AudioMediaType::WAV),
      GqRC::UserContent.video_url("https://example.invalid/a.mp4"),
      GqRC::UserContent.document_base64("AAAA", GqRC::DocumentMediaType::PDF),
    ])])
    body["messages"][0]["content"][0]["input_audio"].should eq(JSON.parse(%({"data":"AAAA","format":"wav"})))
    body["messages"][0]["content"][1]["video_url"]["url"].as_s.should eq("https://example.invalid/a.mp4")
    body["messages"][0]["content"][2]["file"].should eq(JSON.parse(%({"file_data":"data:application/pdf;base64,AAAA","filename":"document.pdf"})))
  end

  it "buffers valid scalar JSON fragments until the streamed call finishes" do
    wire = groq_replay_config.completion(GROQ_REPLAY_MODEL)
    transport = WireSpecStreamTransport.new([
      chat_call(0, "call_1", "lookup", "1"),
      chat_call(0, nil, nil, "2"),
      chat_finish("tool_calls"),
      CHAT_DONE,
    ].map { |frame| Crig::HttpClient::WireFrame.text(frame) })
    response = Crig::Driver::Model.new(wire, transport).stream(GqRC::Request::CompletionRequest.new(chat_history: [GqRC::Message.user("q")])).finish
    calls = response.tool_calls
    calls.size.should eq(1)
    calls[0].provider.try(&.call_id).should eq("call_1")
    calls[0].function.arguments.should eq(JSON.parse("{}"))
    calls[0].function.invalid_arguments.should eq("12")
  end

  it "encodes native replay and model overrides through unary and streamed routed drivers" do
    [false, true].each do |streaming|
      wire = groq_replay_config.completion(GROQ_REPLAY_MODEL)
      frame = %({"id":"reply","object":"chat.completion","model":"reported","choices":[{"index":0,"message":{"role":"assistant","content":"answer"},"finish_reason":"stop"}]})
      transport = WireSpecStreamTransport.new(stream_frames(frame))
      model = Crig::Driver::Model.new(wire, transport)
      turn = groq_replay_turn([groq_replay_text], model: "effective-model")
      request = GqRC::Request::CompletionRequest.new(preamble: "rules", chat_history: [GqRC::Message.user("q"), turn], model: "effective-model")
      response = streaming ? model.stream(request).finish : model.call(request)
      body = JSON.parse(String.new(transport.payloads.first.body.bytes || raise "body"))
      transport.payloads.first.request.resource.should eq("/openai/v1/chat/completions")
      body["model"].as_s.should eq("effective-model")
      body["messages"][0].should eq(JSON.parse(%({"role":"system","content":[{"type":"text","text":"rules"}]})))
      body["messages"][2].should eq(JSON.parse(%({"role":"assistant","content":"answer","vendor":"kept"})))
      response.origin.provider.should eq("groq")
      response.origin.model.should eq("effective-model")
      response.origin.response_model.should eq("reported")
    end
  end
end
