require "../../../../spec_helper"

private alias MiRC = Crig::Completion
private alias MiRW = Crig::Providers::OpenAI::Wire

private MIRA_REPLAY_MODEL = "gpt-4o"

private def mira_replay_config
  Crig::Providers::OpenAI::OpenAIConfig.with_key(MiRW::Dialects::MIRA, "mira-key")
end

private def mira_replay_turn(content : Array(MiRC::AssistantContent), provider : String = "mira", model : String = MIRA_REPLAY_MODEL, stop : MiRC::StopReason = MiRC::StopReason.stop)
  MiRC::Message.assistant(MiRC::AssistantMessage.new(content, MiRC::Origin.new("openai.chat", provider, model), stop))
end

private def mira_replay_text
  MiRC::AssistantContent.text("answer").with_native(JSON.parse(%({"vendor":"kept"})))
end

private def mira_replay_body(
  history : Array(MiRC::Message),
  model : String = MIRA_REPLAY_MODEL,
  tools = [] of MiRC::ToolDefinition,
  choice : MiRC::ToolChoice? = nil,
  additional : JSON::Any? = nil,
) : JSON::Any
  wire = mira_replay_config.chat(model)
  request = MiRC::Request::CompletionRequest.new(chat_history: history, tools: tools, tool_choice: choice, additional_params: additional)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

describe "Mira Chat target-aware replay" do
  it "attaches the shared target on configured and routed descriptors and keeps its route" do
    config = mira_replay_config
    [config.chat(MIRA_REPLAY_MODEL).describe, config.completion(MIRA_REPLAY_MODEL).describe].each do |descriptor|
      target = descriptor.replay || raise "missing replay target"
      target.should be_a(MiRW::Chat::ReplayTarget)
      target.api.as_str.should eq("openai.chat")
      target.provider.should eq("mira")
      target.model.should eq(MIRA_REPLAY_MODEL)
      target.accepts(MIRA_REPLAY_MODEL).tools?.should be_false
    end
    wire = config.chat(MIRA_REPLAY_MODEL)
    wire.quirks.rewrite.mira?.should be_true
    request = MiRC::Request::CompletionRequest.new(chat_history: [MiRC::Message.user("q")])
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    payload = wire.encode(prepared, Crig::Wire::Mode::Unary)
    payload.request.resource.should eq("/v1/chat/completions")
    payload.request.headers["Authorization"].should eq("Bearer mira-key")
  end

  it "replays own native fields while canonicalizing foreign and omitting failed turns" do
    own = mira_replay_turn([mira_replay_text])
    body = mira_replay_body([MiRC::Message.user("q"), own])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer","vendor":"kept"})))
    foreign = mira_replay_turn([mira_replay_text], provider: "other")
    failed = mira_replay_turn([MiRC::AssistantContent.text("failed")], stop: MiRC::StopReason.error("refused"))
    body = mira_replay_body([MiRC::Message.user("q"), foreign, failed])
    body["messages"].as_a.size.should eq(2)
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer"})))
  end

  it "rebuilds stale text without its old native fields" do
    original = mira_replay_text.text || raise "text"
    edited = MiRC::Text.new("edited")
    edited.native = original.native
    block = MiRC::AssistantContent.new(MiRC::AssistantContent::Kind::Text, text: edited)
    body = mira_replay_body([MiRC::Message.user("q"), mira_replay_turn([block])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"edited"})))
  end

  it "preserves native reasoning fields and opaque content parts" do
    reasoning = MiRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"reasoning_content":"plan","reasoning_details":[{"id":"signed"}]})))
    item = JSON.parse(%({"type":"future_part","payload":{"signed":"kept"}}))
    opaque = MiRC::AssistantContent.opaque(MiRC::Opaque.new(item, replay: true))
    body = mira_replay_body([MiRC::Message.user("q"), mira_replay_turn([reasoning, opaque, MiRC::AssistantContent.text("answer")])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer","reasoning_content":"plan","reasoning_details":[{"id":"signed"}]})))
  end

  it "ignores raw layers before building native tools fields and stream options" do
    raw = JSON.parse(%({"model":"wrong","messages":[],"temperature":0.9,"max_tokens":999,"tools":[1],"tool_choice":"required","stream":false,"stream_options":{"include_usage":true},"top_k":5}))
    original = raw.to_json
    wire = mira_replay_config.chat(MIRA_REPLAY_MODEL)
    request = MiRC::Request::CompletionRequest.new(chat_history: [MiRC::Message.user("q")], temperature: 0.25, max_tokens: 12, additional_params: raw)
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    [Crig::Wire::Mode::Unary, Crig::Wire::Mode::Streaming].each do |mode|
      body = JSON.parse(String.new(wire.encode(prepared, mode).body.bytes || raise "body"))
      expected = JSON.parse(%({"model":"gpt-4o","messages":[{"role":"user","content":"q"}],"temperature":0.25,"max_tokens":12}))
      expected.as_h["stream"] = JSON::Any.new(true) if mode.streaming?
      body.should eq(expected)
    end
    raw.to_json.should eq(original)
  end

  it "projects tool calls and results as exact text without advertising tools" do
    block = MiRC::AssistantContent.tool_call("call_foreign", "lookup", JSON.parse(%({"q":1})))
    call = block.tool_call || raise "call"
    result = MiRC::UserContent.new(MiRC::UserContent::Kind::ToolResult, tool_result: call.result([MiRC::ToolResultContent.text("found")]))
    tools = [MiRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))]
    body = mira_replay_body([MiRC::Message.user("q"), mira_replay_turn([block], provider: "other"), MiRC::Message.user([result])], tools: tools, choice: MiRC::ToolChoice.required)
    body["messages"].should eq(JSON.parse(%([
      {"role":"user","content":"q"},
      {"role":"assistant","content":"[called tool lookup with {\\"q\\":1}]"},
      {"role":"user","content":"[tool lookup result] found"}
    ])))
    body.as_h.has_key?("tools").should be_false
    body.as_h.has_key?("tool_choice").should be_false
  end

  it "projects every media type through the shared text-only policy" do
    body = mira_replay_body([MiRC::Message.user([
      MiRC::UserContent.image_url("https://example.invalid/a.png"),
      MiRC::UserContent.audio_base64("AAAA", MiRC::AudioMediaType::WAV),
      MiRC::UserContent.video_url("https://example.invalid/a.mp4"),
      MiRC::UserContent.document_base64("AAAA", MiRC::DocumentMediaType::PDF),
    ])])
    body.to_json.should contain(MiRC::History::USER_IMAGE_OMITTED)
    %w[image_url input_audio video_url file_data].each { |field| body.to_json.should_not contain(field) }
    body["messages"][0]["content"].should be_a(JSON::Any)
    body["messages"][0]["content"].as_s.should_not be_empty
  end

  it "accepts a bare string as a stopped reply on both configured driver paths" do
    [false, true].each do |streaming|
      wire = mira_replay_config.completion(MIRA_REPLAY_MODEL)
      model = Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(stream_frames(%("the whole answer"))))
      request = MiRC::Request::CompletionRequest.new(chat_history: [MiRC::Message.user("q")])
      response = streaming ? model.stream(request).finish : model.call(request)
      response.choice.first.text.try(&.text).should eq("the whole answer")
      response.finish_reason.should eq(MiRC::FinishReason.new(MiRC::FinishReason::Kind::Stop))
      response.usage.should eq(MiRC::Usage.new)
      response.response_id.should be_nil
      response.origin.provider.should eq("mira")
      response.origin.model.should eq(MIRA_REPLAY_MODEL)
    end
  end

  it "encodes native replay and model overrides through unary and streamed routed drivers" do
    [false, true].each do |streaming|
      wire = mira_replay_config.completion(MIRA_REPLAY_MODEL)
      frame = %({"id":"reply","object":"chat.completion","model":"reported","choices":[{"index":0,"message":{"role":"assistant","content":"answer"},"finish_reason":"stop"}]})
      transport = WireSpecStreamTransport.new(stream_frames(frame))
      model = Crig::Driver::Model.new(wire, transport)
      turn = mira_replay_turn([mira_replay_text], model: "effective-model")
      request = MiRC::Request::CompletionRequest.new(preamble: "rules", chat_history: [MiRC::Message.user("q"), turn], model: "effective-model")
      response = streaming ? model.stream(request).finish : model.call(request)
      body = JSON.parse(String.new(transport.payloads.first.body.bytes || raise "body"))
      transport.payloads.first.request.resource.should eq("/v1/chat/completions")
      body["model"].as_s.should eq("effective-model")
      body["messages"][0].should eq(JSON.parse(%({"role":"system","content":"rules"})))
      body["messages"][2].should eq(JSON.parse(%({"role":"assistant","content":"answer","vendor":"kept"})))
      response.origin.provider.should eq("mira")
      response.origin.model.should eq("effective-model")
      response.origin.response_model.should eq("reported")
    end
  end
end
