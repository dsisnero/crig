require "../../../../spec_helper"

private alias HyRC = Crig::Completion
private alias HyRW = Crig::Providers::OpenAI::Wire

private HYPERBOLIC_REPLAY_MODEL = "meta-llama/Meta-Llama-3.1-70B-Instruct"

private def hyperbolic_replay_config
  Crig::Providers::OpenAI::OpenAIConfig.with_key(HyRW::Dialects::HYPERBOLIC, "hyperbolic-key")
end

private def hyperbolic_replay_turn(content : Array(HyRC::AssistantContent), provider : String = "hyperbolic", model : String = HYPERBOLIC_REPLAY_MODEL, stop : HyRC::StopReason = HyRC::StopReason.stop)
  HyRC::Message.assistant(HyRC::AssistantMessage.new(content, HyRC::Origin.new("openai.chat", provider, model), stop))
end

private def hyperbolic_replay_text
  HyRC::AssistantContent.text("answer").with_native(JSON.parse(%({"vendor":"kept"})))
end

private def hyperbolic_replay_body(
  history : Array(HyRC::Message),
  model : String = HYPERBOLIC_REPLAY_MODEL,
  tools = [] of HyRC::ToolDefinition,
  choice : HyRC::ToolChoice? = nil,
  additional : JSON::Any? = nil,
) : JSON::Any
  wire = hyperbolic_replay_config.chat(model)
  request = HyRC::Request::CompletionRequest.new(chat_history: history, tools: tools, tool_choice: choice, additional_params: additional)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

describe "Hyperbolic Chat target-aware replay" do
  it "attaches the shared target on configured and routed descriptors and keeps its route" do
    config = hyperbolic_replay_config
    [config.chat(HYPERBOLIC_REPLAY_MODEL).describe, config.completion(HYPERBOLIC_REPLAY_MODEL).describe].each do |descriptor|
      target = descriptor.replay || raise "missing replay target"
      target.should be_a(HyRW::Chat::ReplayTarget)
      target.api.as_str.should eq("openai.chat")
      target.provider.should eq("hyperbolic")
      target.model.should eq(HYPERBOLIC_REPLAY_MODEL)
      target.accepts(HYPERBOLIC_REPLAY_MODEL).tools?.should be_false
    end
    wire = config.chat(HYPERBOLIC_REPLAY_MODEL)
    wire.quirks.rewrite.none?.should be_true
    request = HyRC::Request::CompletionRequest.new(chat_history: [HyRC::Message.user("q")])
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    payload = wire.encode(prepared, Crig::Wire::Mode::Unary)
    payload.request.resource.should eq("/v1/chat/completions")
    payload.request.headers["Authorization"].should eq("Bearer hyperbolic-key")
  end

  it "replays own native fields while canonicalizing foreign and omitting failed turns" do
    own = hyperbolic_replay_turn([hyperbolic_replay_text])
    body = hyperbolic_replay_body([HyRC::Message.user("q"), own])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer","vendor":"kept"})))
    foreign = hyperbolic_replay_turn([hyperbolic_replay_text], provider: "other")
    failed = hyperbolic_replay_turn([HyRC::AssistantContent.text("failed")], stop: HyRC::StopReason.error("refused"))
    body = hyperbolic_replay_body([HyRC::Message.user("q"), foreign, failed])
    body["messages"].as_a.size.should eq(2)
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer"})))
  end

  it "rebuilds stale text without its old native fields" do
    original = hyperbolic_replay_text.text || raise "text"
    edited = HyRC::Text.new("edited")
    edited.native = original.native
    block = HyRC::AssistantContent.new(HyRC::AssistantContent::Kind::Text, text: edited)
    body = hyperbolic_replay_body([HyRC::Message.user("q"), hyperbolic_replay_turn([block])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"edited"})))
  end

  it "preserves native reasoning fields and opaque content parts" do
    reasoning = HyRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"reasoning_content":"plan","reasoning_details":[{"id":"signed"}]})))
    item = JSON.parse(%({"type":"future_part","payload":{"signed":"kept"}}))
    opaque = HyRC::AssistantContent.opaque(HyRC::Opaque.new(item, replay: true))
    body = hyperbolic_replay_body([HyRC::Message.user("q"), hyperbolic_replay_turn([reasoning, opaque, HyRC::AssistantContent.text("answer")])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":[{"type":"future_part","payload":{"signed":"kept"}},{"type":"text","text":"answer"}],"reasoning_content":"plan","reasoning_details":[{"id":"signed"}]})))
  end

  it "leaves raw merged roles fields empty turns and content arrays unchanged" do
    messages = JSON.parse(%([
      {"role":"assistant","content":"","reasoning_content":"kept","tool_calls":[{"id":"raw"}],"name":"empty"},
      {"role":"tool","tool_call_id":"raw","content":"result"},
      {"role":"assistant","content":[{"type":"text","text":"first"},{"type":"text","text":"second"}]},
      {"role":"assistant","content":[],"vendor":"kept"},
      {"role":"system","content":{"type":"text","text":"later"}}
    ]))
    body = hyperbolic_replay_body([HyRC::Message.user("q")], additional: JSON.parse(%({"messages":#{messages.to_json},"temperature":0.25})))
    body["messages"].should eq(messages)
    body["temperature"].as_f.should eq(0.25)
  end

  it "projects tool calls and results as exact text without advertising tools" do
    block = HyRC::AssistantContent.tool_call("call_foreign", "lookup", JSON.parse(%({"q":1})))
    call = block.tool_call || raise "call"
    result = HyRC::UserContent.new(HyRC::UserContent::Kind::ToolResult, tool_result: call.result([HyRC::ToolResultContent.text("found")]))
    tools = [HyRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))]
    body = hyperbolic_replay_body([HyRC::Message.user("q"), hyperbolic_replay_turn([block], provider: "other"), HyRC::Message.user([result])], tools: tools, choice: HyRC::ToolChoice.required)
    body["messages"].should eq(JSON.parse(%([
      {"role":"user","content":"q"},
      {"role":"assistant","content":"[called tool lookup with {\\"q\\":1}]"},
      {"role":"user","content":"[tool lookup result] found"}
    ])))
    body.as_h.has_key?("tools").should be_false
    body.as_h.has_key?("tool_choice").should be_false
  end

  it "uses catalog image support and unlisted-model fallback while carrying supported media" do
    image = HyRC::UserContent.image_url("https://example.invalid/a.png", detail: HyRC::ImageDetail::High)
    body = hyperbolic_replay_body([HyRC::Message.user([image])], model: "unlisted-vision-model")
    body["messages"][0]["content"][0]["image_url"].should eq(JSON.parse(%({"url":"https://example.invalid/a.png","detail":"high"})))
    body = hyperbolic_replay_body([HyRC::Message.user([image])])
    body.to_json.should contain(HyRC::History::USER_IMAGE_OMITTED)
    body.to_json.should_not contain("image_url")
    body = hyperbolic_replay_body([HyRC::Message.user([
      HyRC::UserContent.audio_base64("AAAA", HyRC::AudioMediaType::WAV),
      HyRC::UserContent.video_url("https://example.invalid/a.mp4"),
      HyRC::UserContent.document_base64("AAAA", HyRC::DocumentMediaType::PDF),
    ])])
    body["messages"][0]["content"][0]["input_audio"].should eq(JSON.parse(%({"data":"AAAA","format":"wav"})))
    body["messages"][0]["content"][1]["video_url"]["url"].as_s.should eq("https://example.invalid/a.mp4")
    body["messages"][0]["content"][2]["file"].should eq(JSON.parse(%({"file_data":"data:application/pdf;base64,AAAA","filename":"document.pdf"})))
  end

  it "encodes native replay and model overrides through unary and streamed routed drivers" do
    [false, true].each do |streaming|
      wire = hyperbolic_replay_config.completion(HYPERBOLIC_REPLAY_MODEL)
      frame = %({"id":"reply","object":"chat.completion","model":"reported","choices":[{"index":0,"message":{"role":"assistant","content":"answer"},"finish_reason":"stop"}]})
      transport = WireSpecStreamTransport.new(stream_frames(frame))
      model = Crig::Driver::Model.new(wire, transport)
      turn = hyperbolic_replay_turn([hyperbolic_replay_text], model: "effective-model")
      request = HyRC::Request::CompletionRequest.new(preamble: "rules", chat_history: [HyRC::Message.user("q"), turn], model: "effective-model")
      response = streaming ? model.stream(request).finish : model.call(request)
      body = JSON.parse(String.new(transport.payloads.first.body.bytes || raise "body"))
      transport.payloads.first.request.resource.should eq("/v1/chat/completions")
      body["model"].as_s.should eq("effective-model")
      body["messages"][0].should eq(JSON.parse(%({"role":"system","content":[{"type":"text","text":"rules"}]})))
      body["messages"][2].should eq(JSON.parse(%({"role":"assistant","content":"answer","vendor":"kept"})))
      response.origin.provider.should eq("hyperbolic")
      response.origin.model.should eq("effective-model")
      response.origin.response_model.should eq("reported")
    end
  end
end
