require "../../../../spec_helper"

private alias LcRC = Crig::Completion
private alias LcRW = Crig::Providers::OpenAI::Wire

private LLAMACPP_REPLAY_MODEL = "LLaMA_CPP"

private def llamacpp_replay_config
  Crig::Providers::OpenAI::OpenAIConfig.with_key(LcRW::Dialects::LLAMACPP, "")
end

private def llamacpp_replay_turn(content : Array(LcRC::AssistantContent), provider : String = "llamacpp", model : String = LLAMACPP_REPLAY_MODEL, stop : LcRC::StopReason = LcRC::StopReason.stop)
  LcRC::Message.assistant(LcRC::AssistantMessage.new(content, LcRC::Origin.new("openai.chat", provider, model), stop))
end

private def llamacpp_replay_text
  LcRC::AssistantContent.text("answer").with_native(JSON.parse(%({"vendor":"kept"})))
end

private def llamacpp_replay_body(
  history : Array(LcRC::Message),
  model : String = LLAMACPP_REPLAY_MODEL,
  tools = [] of LcRC::ToolDefinition,
  choice : LcRC::ToolChoice? = nil,
  additional : JSON::Any? = nil,
) : JSON::Any
  wire = llamacpp_replay_config.chat(model)
  request = LcRC::Request::CompletionRequest.new(chat_history: history, tools: tools, tool_choice: choice, additional_params: additional)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

describe "llama.cpp Chat target-aware replay" do
  it "attaches the shared target on configured and routed descriptors and keeps its route" do
    config = llamacpp_replay_config
    [config.chat(LLAMACPP_REPLAY_MODEL).describe, config.completion(LLAMACPP_REPLAY_MODEL).describe].each do |descriptor|
      target = descriptor.replay || raise "missing replay target"
      target.should be_a(LcRW::Chat::ReplayTarget)
      target.api.as_str.should eq("openai.chat")
      target.provider.should eq("llamacpp")
      target.model.should eq(LLAMACPP_REPLAY_MODEL)
      target.accepts(LLAMACPP_REPLAY_MODEL).tools?.should be_true
    end
    wire = config.chat(LLAMACPP_REPLAY_MODEL)
    wire.quirks.rewrite.llama_cpp?.should be_true
    wire.quirks.emits_complete_single_chunk_tool_calls?.should be_false
    request = LcRC::Request::CompletionRequest.new(chat_history: [LcRC::Message.user("q")])
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    payload = wire.encode(prepared, Crig::Wire::Mode::Unary)
    payload.request.resource.should eq("/v1/chat/completions")
    payload.request.headers.has_key?("Authorization").should be_false
  end

  it "replays own native fields while canonicalizing foreign and omitting failed turns" do
    own = llamacpp_replay_turn([llamacpp_replay_text])
    body = llamacpp_replay_body([LcRC::Message.user("q"), own])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer","vendor":"kept"})))
    foreign = llamacpp_replay_turn([llamacpp_replay_text], provider: "other")
    failed = llamacpp_replay_turn([LcRC::AssistantContent.text("failed")], stop: LcRC::StopReason.error("refused"))
    body = llamacpp_replay_body([LcRC::Message.user("q"), foreign, failed])
    body["messages"].as_a.size.should eq(2)
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer"})))
  end

  it "rebuilds stale text without its old native fields" do
    original = llamacpp_replay_text.text || raise "text"
    edited = LcRC::Text.new("edited")
    edited.native = original.native
    block = LcRC::AssistantContent.new(LcRC::AssistantContent::Kind::Text, text: edited)
    body = llamacpp_replay_body([LcRC::Message.user("q"), llamacpp_replay_turn([block])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"edited"})))
  end

  it "preserves native reasoning fields and opaque content parts" do
    reasoning = LcRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"reasoning_content":"plan","reasoning_details":[{"id":"signed"}]})))
    item = JSON.parse(%({"type":"future_part","payload":{"signed":"kept"}}))
    opaque = LcRC::AssistantContent.opaque(LcRC::Opaque.new(item, replay: true))
    body = llamacpp_replay_body([LcRC::Message.user("q"), llamacpp_replay_turn([reasoning, opaque, LcRC::AssistantContent.text("answer")])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":[{"type":"future_part","payload":{"signed":"kept"}},{"type":"text","text":"answer"}],"reasoning_content":"plan","reasoning_details":[{"id":"signed"}]})))
  end

  it "rebuilds stale reasoning without signed native details" do
    original = LcRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"reasoning_content":"plan","reasoning_details":[{"id":"signed"}]}))).reasoning || raise "reasoning"
    edited = LcRC::Reasoning.new("edited")
    edited.native = original.native
    block = LcRC::AssistantContent.new(LcRC::AssistantContent::Kind::Reasoning, reasoning: edited)
    body = llamacpp_replay_body([LcRC::Message.user("q"), llamacpp_replay_turn([block, LcRC::AssistantContent.text("answer")])])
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
    body = llamacpp_replay_body([LcRC::Message.user("q")], additional: JSON.parse(%({"messages":#{messages.to_json},"temperature":0.25})))
    body["messages"].should eq(messages)
    body["temperature"].as_f.should eq(0.25)
  end

  it "pairs canonical tool calls and results by their sanitized identity" do
    block = LcRC::AssistantContent.tool_call("call_a|item_b", "lookup", JSON.parse(%({"q":1})))
    call = block.tool_call || raise "call"
    result = LcRC::UserContent.new(LcRC::UserContent::Kind::ToolResult, tool_result: call.result([LcRC::ToolResultContent.text("found")]))
    body = llamacpp_replay_body([LcRC::Message.user("q"), llamacpp_replay_turn([block], provider: "other"), LcRC::Message.user([result])], tools: [LcRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))])
    body["messages"][1]["tool_calls"][0]["id"].as_s.should eq("call_a_item_b")
    body["messages"][2]["tool_call_id"].as_s.should eq("call_a_item_b")
    body["messages"][2]["content"].as_s.should eq("found")
  end

  it "appends raw tools unchanged after typed tools without compound folding" do
    tools = [LcRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))]
    raw = JSON.parse(%({"tools":[{"type":"browser_search"},{"type":"function","function":{"name":"raw","parameters":{},"vendor":"kept"}},{"type":"browser_search"}],"compound_custom":{"enabled_tools":[{"type":"other"}]}}))
    original = raw.to_json
    body = llamacpp_replay_body([LcRC::Message.user("q")], tools: tools, choice: LcRC::ToolChoice.required, additional: raw)
    body["tools"].as_a.size.should eq(4)
    body["tools"][0]["function"]["name"].as_s.should eq("lookup")
    body["tools"].as_a[1..].should eq(raw["tools"].as_a)
    body["tool_choice"].as_s.should eq("required")
    body["compound_custom"].should eq(raw["compound_custom"])
    raw.to_json.should eq(original)
  end

  it "retains choices for raw-only tools and omits an empty raw tools array" do
    body = llamacpp_replay_body([LcRC::Message.user("q")], choice: LcRC::ToolChoice.required, additional: JSON.parse(%({"tools":[{"type":"browser_search"}]})))
    body["tool_choice"].as_s.should eq("required")
    body["tools"].should eq(JSON.parse(%([{"type":"browser_search"}])))
    body.as_h.has_key?("compound_custom").should be_false
    [%({"tools":[]}), %({"tools":null})].each do |params|
      body = llamacpp_replay_body([LcRC::Message.user("q")], choice: LcRC::ToolChoice.required, additional: JSON.parse(params))
      body.as_h.has_key?("tools").should be_false
      body.as_h.has_key?("tool_choice").should be_false
    end
  end

  it "defers structured output beside raw tools until a result exists" do
    wire = llamacpp_replay_config.chat(LLAMACPP_REPLAY_MODEL)
    request = LcRC::Request::CompletionRequest.new(chat_history: [LcRC::Message.user("q")], output_schema: JSON.parse(%({"type":"object","properties":{}})), additional_params: JSON.parse(%({"tools":[{"type":"browser_search"}]})))
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    body = JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
    body.as_h.has_key?("response_format").should be_false
  end

  it "uses catalog image support and unlisted-model fallback while carrying supported media" do
    image = LcRC::UserContent.image_url("https://example.invalid/a.png", detail: LcRC::ImageDetail::High)
    body = llamacpp_replay_body([LcRC::Message.user([image])], model: "unlisted-llama-4-vision")
    body["messages"][0]["content"][0]["image_url"].should eq(JSON.parse(%({"url":"https://example.invalid/a.png","detail":"high"})))
    body = llamacpp_replay_body([LcRC::Message.user([image])])
    body["messages"][0]["content"][0]["image_url"]["url"].as_s.should eq("https://example.invalid/a.png")
    body = llamacpp_replay_body([LcRC::Message.user([
      LcRC::UserContent.audio_base64("AAAA", LcRC::AudioMediaType::WAV),
      LcRC::UserContent.video_url("https://example.invalid/a.mp4"),
      LcRC::UserContent.document_base64("AAAA", LcRC::DocumentMediaType::PDF),
    ])])
    body["messages"][0]["content"][0]["input_audio"].should eq(JSON.parse(%({"data":"AAAA","format":"wav"})))
    body["messages"][0]["content"][1]["video_url"]["url"].as_s.should eq("https://example.invalid/a.mp4")
    body["messages"][0]["content"][2]["file"].should eq(JSON.parse(%({"file_data":"data:application/pdf;base64,AAAA","filename":"document.pdf"})))
  end

  it "carries a supported tool-result image instead of a text placeholder" do
    block = LcRC::AssistantContent.tool_call("call_1", "lookup", JSON.parse(%({"q":1})))
    call = block.tool_call || raise "call"
    image = LcRC::ToolResultContent.image_base64("iVBORw0KGgo=", LcRC::ImageMediaType::PNG)
    result = LcRC::UserContent.new(LcRC::UserContent::Kind::ToolResult, tool_result: call.result([image]))
    tools = [LcRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))]
    body = llamacpp_replay_body([LcRC::Message.user("q"), llamacpp_replay_turn([block]), LcRC::Message.user([result])], tools: tools)
    body["messages"][2]["content"][0]["image_url"]["url"].as_s.should eq("data:image/png;base64,iVBORw0KGgo=")
    body["messages"][2]["tool_call_id"].as_s.should eq("call_1")
  end

  it "refuses a forced function from the final merged body including raw-only choices" do
    forced = JSON.parse(%({"tool_choice":{"function":{"name":"lookup"}}}))
    error = expect_raises(Crig::EncodeError) { llamacpp_replay_body([LcRC::Message.user("q")], additional: forced) }
    error.message.should eq("RequestError: llama.cpp cannot force a specific tool: `llama-server` accepts only `auto`, `none` or `required` for tool_choice and silently treats anything else as `auto`, so requesting `lookup` would return whichever tool the model picked. Use `ToolChoice::Required` to force a call, or advertise only `lookup` in `tools`.")
    tools = [LcRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))]
    body = llamacpp_replay_body([LcRC::Message.user("q")], tools: tools, choice: LcRC::ToolChoice.specific(["lookup"]), additional: JSON.parse(%({"tool_choice":"auto"})))
    body["tool_choice"].as_s.should eq("auto")
  end

  it "keeps auto none and required choices and optional keyed authentication" do
    %w[auto none required].each do |choice|
      body = llamacpp_replay_body([LcRC::Message.user("q")], additional: JSON.parse(%({"tool_choice":"#{choice}"})))
      body["tool_choice"].as_s.should eq(choice)
    end
    wire = Crig::Providers::OpenAI::OpenAIConfig.with_key(LcRW::Dialects::LLAMACPP, "server-key").chat(LLAMACPP_REPLAY_MODEL)
    request = LcRC::Request::CompletionRequest.new(chat_history: [LcRC::Message.user("q")])
    encoded = wire.encode(Crig::Operation::Completion.new.prepare(request, wire.describe), Crig::Wire::Mode::Unary)
    encoded.request.headers["Authorization"].should eq("Bearer server-key")
  end

  it "buffers valid scalar JSON fragments until the streamed call finishes" do
    wire = llamacpp_replay_config.completion(LLAMACPP_REPLAY_MODEL)
    transport = WireSpecStreamTransport.new([
      chat_call(0, "call_1", "lookup", "1"),
      chat_call(0, nil, nil, "2"),
      chat_finish("tool_calls"),
      CHAT_DONE,
    ].map { |frame| Crig::HttpClient::WireFrame.text(frame) })
    response = Crig::Driver::Model.new(wire, transport).stream(LcRC::Request::CompletionRequest.new(chat_history: [LcRC::Message.user("q")])).finish
    calls = response.tool_calls
    calls.size.should eq(1)
    calls[0].provider.try(&.call_id).should eq("call_1")
    calls[0].function.arguments.should eq(JSON.parse("{}"))
    calls[0].function.invalid_arguments.should eq("12")
  end

  it "encodes native replay and model overrides through unary and streamed routed drivers" do
    [false, true].each do |streaming|
      wire = llamacpp_replay_config.completion(LLAMACPP_REPLAY_MODEL)
      frame = %({"id":"reply","object":"chat.completion","model":"reported","choices":[{"index":0,"message":{"role":"assistant","content":"answer"},"finish_reason":"stop"}]})
      transport = WireSpecStreamTransport.new(stream_frames(frame))
      model = Crig::Driver::Model.new(wire, transport)
      turn = llamacpp_replay_turn([llamacpp_replay_text], model: "effective-model")
      request = LcRC::Request::CompletionRequest.new(preamble: "rules", chat_history: [LcRC::Message.user("q"), turn], model: "effective-model")
      response = streaming ? model.stream(request).finish : model.call(request)
      body = JSON.parse(String.new(transport.payloads.first.body.bytes || raise "body"))
      transport.payloads.first.request.resource.should eq("/v1/chat/completions")
      body["model"].as_s.should eq("effective-model")
      body["messages"][0].should eq(JSON.parse(%({"role":"system","content":[{"type":"text","text":"rules"}]})))
      body["messages"][2].should eq(JSON.parse(%({"role":"assistant","content":"answer","vendor":"kept"})))
      response.origin.provider.should eq("llamacpp")
      response.origin.model.should eq("effective-model")
      response.origin.response_model.should eq("reported")
    end
  end
end
