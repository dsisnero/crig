require "../../../../spec_helper"

private alias MsRC = Crig::Completion
private alias MsRW = Crig::Providers::OpenAI::Wire

private MOONSHOT_REPLAY_MODEL = "kimi-k9-unlisted"

private def moonshot_replay_config
  Crig::Providers::OpenAI::OpenAIConfig.with_key(MsRW::Dialects::MOONSHOT, "moonshot-key")
end

private def moonshot_replay_turn(content : Array(MsRC::AssistantContent), provider : String = "moonshot", model : String = MOONSHOT_REPLAY_MODEL, stop : MsRC::StopReason = MsRC::StopReason.stop)
  MsRC::Message.assistant(MsRC::AssistantMessage.new(content, MsRC::Origin.new("openai.chat", provider, model), stop))
end

private def moonshot_replay_text
  MsRC::AssistantContent.text("answer").with_native(JSON.parse(%({"vendor":"kept"})))
end

private def moonshot_replay_body(
  history : Array(MsRC::Message),
  model : String = MOONSHOT_REPLAY_MODEL,
  tools = [] of MsRC::ToolDefinition,
  choice : MsRC::ToolChoice? = nil,
  additional : JSON::Any? = nil,
) : JSON::Any
  wire = moonshot_replay_config.chat(model)
  request = MsRC::Request::CompletionRequest.new(chat_history: history, tools: tools, tool_choice: choice, additional_params: additional)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

describe "Moonshot Chat target-aware replay" do
  it "attaches the shared target on configured and routed descriptors and keeps its route" do
    config = moonshot_replay_config
    [config.chat(MOONSHOT_REPLAY_MODEL).describe, config.completion(MOONSHOT_REPLAY_MODEL).describe].each do |descriptor|
      target = descriptor.replay || raise "missing replay target"
      target.should be_a(MsRW::Chat::ReplayTarget)
      target.api.as_str.should eq("openai.chat")
      target.provider.should eq("moonshot")
      target.model.should eq(MOONSHOT_REPLAY_MODEL)
      target.accepts(MOONSHOT_REPLAY_MODEL).tools?.should be_true
    end
    wire = config.chat(MOONSHOT_REPLAY_MODEL)
    wire.quirks.rewrite.moonshot?.should be_true
    wire.quirks.emits_complete_single_chunk_tool_calls?.should be_false
    request = MsRC::Request::CompletionRequest.new(chat_history: [MsRC::Message.user("q")])
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    payload = wire.encode(prepared, Crig::Wire::Mode::Unary)
    payload.request.resource.should eq("/v1/chat/completions")
    payload.request.headers["Authorization"].should eq("Bearer moonshot-key")
  end

  it "replays own native fields while canonicalizing foreign and omitting failed turns" do
    own = moonshot_replay_turn([moonshot_replay_text])
    body = moonshot_replay_body([MsRC::Message.user("q"), own])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer","vendor":"kept"})))
    foreign = moonshot_replay_turn([moonshot_replay_text], provider: "other")
    failed = moonshot_replay_turn([MsRC::AssistantContent.text("failed")], stop: MsRC::StopReason.error("refused"))
    body = moonshot_replay_body([MsRC::Message.user("q"), foreign, failed])
    body["messages"].as_a.size.should eq(2)
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer"})))
  end

  it "rebuilds stale text without its old native fields" do
    original = moonshot_replay_text.text || raise "text"
    edited = MsRC::Text.new("edited")
    edited.native = original.native
    block = MsRC::AssistantContent.new(MsRC::AssistantContent::Kind::Text, text: edited)
    body = moonshot_replay_body([MsRC::Message.user("q"), moonshot_replay_turn([block])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"edited"})))
  end

  it "preserves native reasoning fields and opaque content parts" do
    reasoning = MsRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"reasoning_content":"plan","reasoning_details":[{"id":"signed"}]})))
    item = JSON.parse(%({"type":"future_part","payload":{"signed":"kept"}}))
    opaque = MsRC::AssistantContent.opaque(MsRC::Opaque.new(item, replay: true))
    body = moonshot_replay_body([MsRC::Message.user("q"), moonshot_replay_turn([reasoning, opaque, MsRC::AssistantContent.text("answer")])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":[{"type":"future_part","payload":{"signed":"kept"}},{"type":"text","text":"answer"}],"reasoning_content":"plan","reasoning_details":[{"id":"signed"}]})))
  end

  it "rebuilds stale reasoning without signed native details" do
    original = MsRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"reasoning_content":"plan","reasoning_details":[{"id":"signed"}]}))).reasoning || raise "reasoning"
    edited = MsRC::Reasoning.new("edited")
    edited.native = original.native
    block = MsRC::AssistantContent.new(MsRC::AssistantContent::Kind::Reasoning, reasoning: edited)
    body = moonshot_replay_body([MsRC::Message.user("q"), moonshot_replay_turn([block, MsRC::AssistantContent.text("answer")])])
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
    body = moonshot_replay_body([MsRC::Message.user("q")], additional: JSON.parse(%({"messages":#{messages.to_json},"temperature":0.25})))
    body["messages"].should eq(messages)
    body["temperature"].as_f.should eq(0.25)
  end

  it "pairs canonical tool calls and results by their sanitized identity" do
    block = MsRC::AssistantContent.tool_call("call_a|item_b", "lookup", JSON.parse(%({"q":1})))
    call = block.tool_call || raise "call"
    result = MsRC::UserContent.new(MsRC::UserContent::Kind::ToolResult, tool_result: call.result([MsRC::ToolResultContent.text("found")]))
    body = moonshot_replay_body([MsRC::Message.user("q"), moonshot_replay_turn([block], provider: "other"), MsRC::Message.user([result])], tools: [MsRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))])
    body["messages"][1]["tool_calls"][0]["id"].as_s.should eq("call_a_item_b")
    body["messages"][2]["tool_call_id"].as_s.should eq("call_a_item_b")
    body["messages"][2]["content"].as_s.should eq("found")
  end

  it "appends raw tools unchanged after typed tools without compound folding" do
    tools = [MsRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))]
    raw = JSON.parse(%({"tools":[{"type":"browser_search"},{"type":"function","function":{"name":"raw","parameters":{},"vendor":"kept"}},{"type":"browser_search"}],"compound_custom":{"enabled_tools":[{"type":"other"}]}}))
    original = raw.to_json
    body = moonshot_replay_body([MsRC::Message.user("q")], tools: tools, choice: MsRC::ToolChoice.required, additional: raw)
    body["tools"].as_a.size.should eq(4)
    body["tools"][0]["function"]["name"].as_s.should eq("lookup")
    body["tools"].as_a[1..].should eq(raw["tools"].as_a)
    body["tool_choice"].as_s.should eq("auto")
    body["compound_custom"].should eq(raw["compound_custom"])
    raw.to_json.should eq(original)
  end

  it "retains choices for raw-only tools and omits an empty raw tools array" do
    body = moonshot_replay_body([MsRC::Message.user("q")], choice: MsRC::ToolChoice.required, additional: JSON.parse(%({"tools":[{"type":"browser_search"}]})))
    body["tool_choice"].as_s.should eq("auto")
    body["tools"].should eq(JSON.parse(%([{"type":"browser_search"}])))
    body.as_h.has_key?("compound_custom").should be_false
    [%({"tools":[]}), %({"tools":null})].each do |params|
      body = moonshot_replay_body([MsRC::Message.user("q")], choice: MsRC::ToolChoice.required, additional: JSON.parse(params))
      body.as_h.has_key?("tools").should be_false
      body.as_h.has_key?("tool_choice").should be_false
    end
  end

  it "omits unsupported structured output beside raw tools" do
    wire = moonshot_replay_config.chat(MOONSHOT_REPLAY_MODEL)
    request = MsRC::Request::CompletionRequest.new(chat_history: [MsRC::Message.user("q")], output_schema: JSON.parse(%({"type":"object","properties":{}})), additional_params: JSON.parse(%({"tools":[{"type":"browser_search"}]})))
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    body = JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
    body.as_h.has_key?("response_format").should be_false
  end

  it "uses catalog image support and unlisted-model fallback while carrying supported media" do
    image = MsRC::UserContent.image_url("https://example.invalid/a.png", detail: MsRC::ImageDetail::High)
    body = moonshot_replay_body([MsRC::Message.user([image])], model: "kimi-k9-unlisted-preview")
    body["messages"][0]["content"][0]["image_url"].should eq(JSON.parse(%({"url":"https://example.invalid/a.png","detail":"high"})))
    body = moonshot_replay_body([MsRC::Message.user([image])], model: "moonshot-v1-999k")
    body.to_json.should contain(MsRC::History::USER_IMAGE_OMITTED)
    body.to_json.should_not contain("image_url")
    body = moonshot_replay_body([MsRC::Message.user([
      MsRC::UserContent.audio_base64("AAAA", MsRC::AudioMediaType::WAV),
      MsRC::UserContent.video_url("https://example.invalid/a.mp4"),
      MsRC::UserContent.document_base64("AAAA", MsRC::DocumentMediaType::PDF),
    ])])
    body["messages"][0]["content"][0]["input_audio"].should eq(JSON.parse(%({"data":"AAAA","format":"wav"})))
    body["messages"][0]["content"][1]["video_url"]["url"].as_s.should eq("https://example.invalid/a.mp4")
    body["messages"][0]["content"][2]["file"].should eq(JSON.parse(%({"file_data":"data:application/pdf;base64,AAAA","filename":"document.pdf"})))
  end

  it "refuses raw forced choices after merging and lets raw auto replace a typed forced value" do
    error = expect_raises(Crig::EncodeError) do
      moonshot_replay_body([MsRC::Message.user("q")], additional: JSON.parse(%({"tool_choice":{"function":{"name":"lookup"}}})))
    end
    error.message.should eq("RequestError: Moonshot does not support forcing a specific tool")
    tools = [MsRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))]
    body = moonshot_replay_body([MsRC::Message.user("q")], tools: tools, choice: MsRC::ToolChoice.specific(["lookup"]), additional: JSON.parse(%({"tool_choice":"auto"})))
    body["tool_choice"].as_s.should eq("auto")
    body["messages"].as_a.size.should eq(1)
  end

  it "steers the final required value once after raw messages override history" do
    raw = JSON.parse(%({"tool_choice":"required","messages":[{"role":"assistant","content":"raw","name":"kept"}]}))
    body = moonshot_replay_body([MsRC::Message.user("q")], additional: raw)
    body["tool_choice"].as_s.should eq("auto")
    body["messages"].should eq(JSON.parse(%([
      {"role":"assistant","content":"raw","name":"kept"},
      {"role":"user","content":"Please select a tool to handle the current issue."}
    ])))
    raw["messages"].as_a.size.should eq(1)
    body = moonshot_replay_body([MsRC::Message.user("q")], additional: JSON.parse(%({"tool_choice":"required","messages":null})))
    body["tool_choice"].as_s.should eq("auto")
    body["messages"].raw.should be_nil
  end

  it "adopts the China descriptor with the same native policy and route" do
    config = Crig::Providers::OpenAI::OpenAIConfig.with_key(MsRW::Dialects::MOONSHOT_CHINA, "key")
    [config.chat(MOONSHOT_REPLAY_MODEL), config.completion(MOONSHOT_REPLAY_MODEL)].each do |wire|
      target = wire.describe.replay || raise "target"
      target.provider.should eq("moonshot")
      request = MsRC::Request::CompletionRequest.new(chat_history: [MsRC::Message.user("q"), moonshot_replay_turn([moonshot_replay_text])])
      prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
      encoded = wire.encode(prepared, Crig::Wire::Mode::Unary)
      encoded.request.resource.should eq("/v1/chat/completions")
      body = JSON.parse(String.new(encoded.body.bytes || raise "body"))
      body["messages"][1]["vendor"].as_s.should eq("kept")
    end
  end

  it "buffers valid scalar JSON fragments until the streamed call finishes" do
    wire = moonshot_replay_config.completion(MOONSHOT_REPLAY_MODEL)
    transport = WireSpecStreamTransport.new([
      chat_call(0, "call_1", "lookup", "1"),
      chat_call(0, nil, nil, "2"),
      chat_finish("tool_calls"),
      CHAT_DONE,
    ].map { |frame| Crig::HttpClient::WireFrame.text(frame) })
    response = Crig::Driver::Model.new(wire, transport).stream(MsRC::Request::CompletionRequest.new(chat_history: [MsRC::Message.user("q")])).finish
    calls = response.tool_calls
    calls.size.should eq(1)
    calls[0].provider.try(&.call_id).should eq("call_1")
    calls[0].function.arguments.should eq(JSON.parse("{}"))
    calls[0].function.invalid_arguments.should eq("12")
  end

  it "encodes native replay and model overrides through unary and streamed routed drivers" do
    [MsRW::Dialects::MOONSHOT, MsRW::Dialects::MOONSHOT_CHINA].each do |dialect|
      [false, true].each do |streaming|
        wire = Crig::Providers::OpenAI::OpenAIConfig.with_key(dialect, "moonshot-key").completion(MOONSHOT_REPLAY_MODEL)
        frame = %({"id":"reply","object":"chat.completion","model":"reported","choices":[{"index":0,"message":{"role":"assistant","content":"answer"},"finish_reason":"stop"}]})
        transport = WireSpecStreamTransport.new(stream_frames(frame))
        model = Crig::Driver::Model.new(wire, transport)
        turn = moonshot_replay_turn([moonshot_replay_text], model: "effective-model")
        request = MsRC::Request::CompletionRequest.new(preamble: "rules", chat_history: [MsRC::Message.user("q"), turn], model: "effective-model")
        response = streaming ? model.stream(request).finish : model.call(request)
        body = JSON.parse(String.new(transport.payloads.first.body.bytes || raise "body"))
        transport.payloads.first.request.resource.should eq("/v1/chat/completions")
        body["model"].as_s.should eq("effective-model")
        body["messages"][0].should eq(JSON.parse(%({"role":"system","content":[{"type":"text","text":"rules"}]})))
        body["messages"][2].should eq(JSON.parse(%({"role":"assistant","content":"answer","vendor":"kept"})))
        response.origin.provider.should eq("moonshot")
        response.origin.model.should eq("effective-model")
        response.origin.response_model.should eq("reported")
      end
    end
  end
end
