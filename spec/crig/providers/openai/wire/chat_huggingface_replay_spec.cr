require "../../../../spec_helper"

private alias HfRC = Crig::Completion
private alias HfRW = Crig::Providers::OpenAI::Wire

private HUGGINGFACE_REPLAY_MODEL = "unlisted-router-model"

private def huggingface_replay_config
  Crig::Providers::OpenAI::OpenAIConfig.with_key(HfRW::Dialects::HUGGINGFACE, "huggingface-key")
end

private def huggingface_replay_turn(content : Array(HfRC::AssistantContent), provider : String = "huggingface", model : String = HUGGINGFACE_REPLAY_MODEL, stop : HfRC::StopReason = HfRC::StopReason.stop)
  HfRC::Message.assistant(HfRC::AssistantMessage.new(content, HfRC::Origin.new("openai.chat", provider, model), stop))
end

private def huggingface_replay_text
  HfRC::AssistantContent.text("answer").with_native(JSON.parse(%({"vendor":"kept"})))
end

private def huggingface_replay_body(
  history : Array(HfRC::Message),
  model : String = HUGGINGFACE_REPLAY_MODEL,
  tools = [] of HfRC::ToolDefinition,
  choice : HfRC::ToolChoice? = nil,
  additional : JSON::Any? = nil,
) : JSON::Any
  wire = huggingface_replay_config.chat(model)
  request = HfRC::Request::CompletionRequest.new(chat_history: history, tools: tools, tool_choice: choice, additional_params: additional)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

describe "Hugging Face Chat target-aware replay" do
  it "attaches the shared target on configured and routed descriptors and keeps its route" do
    config = huggingface_replay_config
    [config.chat(HUGGINGFACE_REPLAY_MODEL).describe, config.completion(HUGGINGFACE_REPLAY_MODEL).describe].each do |descriptor|
      target = descriptor.replay || raise "missing replay target"
      target.should be_a(HfRW::Chat::ReplayTarget)
      target.api.as_str.should eq("openai.chat")
      target.provider.should eq("huggingface")
      target.model.should eq(HUGGINGFACE_REPLAY_MODEL)
      target.accepts(HUGGINGFACE_REPLAY_MODEL).tools?.should be_true
    end
    wire = config.chat(HUGGINGFACE_REPLAY_MODEL)
    wire.quirks.rewrite.hugging_face_router?.should be_true
    wire.quirks.emits_complete_single_chunk_tool_calls?.should be_false
    request = HfRC::Request::CompletionRequest.new(chat_history: [HfRC::Message.user("q")])
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    payload = wire.encode(prepared, Crig::Wire::Mode::Unary)
    payload.request.resource.should eq("/v1/chat/completions")
    payload.request.headers["Authorization"].should eq("Bearer huggingface-key")
  end

  it "replays own native fields while canonicalizing foreign and omitting failed turns" do
    own = huggingface_replay_turn([huggingface_replay_text])
    body = huggingface_replay_body([HfRC::Message.user("q"), own])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer","vendor":"kept"})))
    foreign = huggingface_replay_turn([huggingface_replay_text], provider: "other")
    failed = huggingface_replay_turn([HfRC::AssistantContent.text("failed")], stop: HfRC::StopReason.error("refused"))
    body = huggingface_replay_body([HfRC::Message.user("q"), foreign, failed])
    body["messages"].as_a.size.should eq(2)
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer"})))
  end

  it "rebuilds stale text without its old native fields" do
    original = huggingface_replay_text.text || raise "text"
    edited = HfRC::Text.new("edited")
    edited.native = original.native
    block = HfRC::AssistantContent.new(HfRC::AssistantContent::Kind::Text, text: edited)
    body = huggingface_replay_body([HfRC::Message.user("q"), huggingface_replay_turn([block])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"edited"})))
  end

  it "preserves native reasoning fields and opaque content parts" do
    reasoning = HfRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"reasoning_content":"plan","reasoning_details":[{"id":"signed"}]})))
    item = JSON.parse(%({"type":"future_part","payload":{"signed":"kept"}}))
    opaque = HfRC::AssistantContent.opaque(HfRC::Opaque.new(item, replay: true))
    body = huggingface_replay_body([HfRC::Message.user("q"), huggingface_replay_turn([reasoning, opaque, HfRC::AssistantContent.text("answer")])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":[{"type":"future_part","payload":{"signed":"kept"}},{"type":"text","text":"answer"}],"reasoning_content":"plan","reasoning_details":[{"id":"signed"}]})))
  end

  it "rebuilds stale reasoning without signed native details" do
    original = HfRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"reasoning_content":"plan","reasoning_details":[{"id":"signed"}]}))).reasoning || raise "reasoning"
    edited = HfRC::Reasoning.new("edited")
    edited.native = original.native
    block = HfRC::AssistantContent.new(HfRC::AssistantContent::Kind::Reasoning, reasoning: edited)
    body = huggingface_replay_body([HfRC::Message.user("q"), huggingface_replay_turn([block, HfRC::AssistantContent.text("answer")])])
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
    body = huggingface_replay_body([HfRC::Message.user("q")], additional: JSON.parse(%({"messages":#{messages.to_json},"temperature":0.25})))
    body["messages"].should eq(messages)
    body["temperature"].as_f.should eq(0.25)
  end

  it "pairs canonical tool calls and results by their sanitized identity" do
    block = HfRC::AssistantContent.tool_call("call_a|item_b", "lookup", JSON.parse(%({"q":1})))
    call = block.tool_call || raise "call"
    result = HfRC::UserContent.new(HfRC::UserContent::Kind::ToolResult, tool_result: call.result([HfRC::ToolResultContent.text("found")]))
    body = huggingface_replay_body([HfRC::Message.user("q"), huggingface_replay_turn([block], provider: "other"), HfRC::Message.user([result])], tools: [HfRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))])
    body["messages"][1]["tool_calls"][0]["id"].as_s.should eq("call_a_item_b")
    body["messages"][2]["tool_call_id"].as_s.should eq("call_a_item_b")
    body["messages"][2]["content"].as_s.should eq("found")
  end

  it "appends raw tools unchanged after typed tools without compound folding" do
    tools = [HfRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))]
    raw = JSON.parse(%({"tools":[{"type":"browser_search"},{"type":"function","function":{"name":"raw","parameters":{},"vendor":"kept"}},{"type":"browser_search"}],"compound_custom":{"enabled_tools":[{"type":"other"}]}}))
    original = raw.to_json
    body = huggingface_replay_body([HfRC::Message.user("q")], tools: tools, choice: HfRC::ToolChoice.required, additional: raw)
    body["tools"].as_a.size.should eq(4)
    body["tools"][0]["function"]["name"].as_s.should eq("lookup")
    body["tools"].as_a[1..].should eq(raw["tools"].as_a)
    body["tool_choice"].as_s.should eq("required")
    body["compound_custom"].should eq(raw["compound_custom"])
    raw.to_json.should eq(original)
  end

  it "retains choices for raw-only tools and omits an empty raw tools array" do
    body = huggingface_replay_body([HfRC::Message.user("q")], choice: HfRC::ToolChoice.required, additional: JSON.parse(%({"tools":[{"type":"browser_search"}]})))
    body["tool_choice"].as_s.should eq("required")
    body["tools"].should eq(JSON.parse(%([{"type":"browser_search"}])))
    body.as_h.has_key?("compound_custom").should be_false
    [%({"tools":[]}), %({"tools":null})].each do |params|
      body = huggingface_replay_body([HfRC::Message.user("q")], choice: HfRC::ToolChoice.required, additional: JSON.parse(params))
      body.as_h.has_key?("tools").should be_false
      body.as_h.has_key?("tool_choice").should be_false
    end
  end

  it "omits unsupported structured output beside raw tools" do
    wire = huggingface_replay_config.chat(HUGGINGFACE_REPLAY_MODEL)
    request = HfRC::Request::CompletionRequest.new(chat_history: [HfRC::Message.user("q")], output_schema: JSON.parse(%({"type":"object","properties":{}})), additional_params: JSON.parse(%({"tools":[{"type":"browser_search"}]})))
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    body = JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
    body.as_h.has_key?("response_format").should be_false
  end

  it "uses catalog image support and unlisted-model fallback while carrying supported media" do
    image = HfRC::UserContent.image_url("https://example.invalid/a.png", detail: HfRC::ImageDetail::High)
    body = huggingface_replay_body([HfRC::Message.user([image])], model: "unlisted-router-vision")
    body["messages"][0]["content"][0]["image_url"].should eq(JSON.parse(%({"url":"https://example.invalid/a.png","detail":"high"})))
    body = huggingface_replay_body([HfRC::Message.user([image])])
    body["messages"][0]["content"][0]["image_url"]["url"].as_s.should eq("https://example.invalid/a.png")
    body = huggingface_replay_body([HfRC::Message.user([
      HfRC::UserContent.audio_base64("AAAA", HfRC::AudioMediaType::WAV),
      HfRC::UserContent.video_url("https://example.invalid/a.mp4"),
      HfRC::UserContent.document_base64("AAAA", HfRC::DocumentMediaType::PDF),
    ])])
    body["messages"][0]["content"][0]["input_audio"].should eq(JSON.parse(%({"data":"AAAA","format":"wav"})))
    body["messages"][0]["content"][1]["video_url"]["url"].as_s.should eq("https://example.invalid/a.mp4")
    body["messages"][0]["content"][2]["file"].should eq(JSON.parse(%({"file_data":"data:application/pdf;base64,AAAA","filename":"document.pdf"})))
  end

  it "uses the native policy on each backend without adding URL segments" do
    routes = [HfRW::SubRoute.hf_inference, HfRW::SubRoute.together, HfRW::SubRoute.sambanova, HfRW::SubRoute.fireworks, HfRW::SubRoute.hyperbolic, HfRW::SubRoute.nebius, HfRW::SubRoute.novita, HfRW::SubRoute.custom("custom-backend")]
    routes.each do |route|
      config = huggingface_replay_config.with_sub_route(route)
      [config.chat("model"), config.completion("model")].each do |wire|
        wire.describe.replay.should be_a(HfRW::Chat::ReplayTarget)
        request = HfRC::Request::CompletionRequest.new(chat_history: [HfRC::Message.user("q")])
        prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
        encoded = wire.encode(prepared, Crig::Wire::Mode::Unary)
        encoded.request.resource.should eq("/v1/chat/completions")
        body = JSON.parse(String.new(encoded.body.bytes || raise "body"))
        expected = route.kind.fireworks? ? "accounts/fireworks/models/model" : "model"
        body["model"].as_s.should eq(expected)
      end
    end
  end

  it "qualifies the effective model once before raw model precedence" do
    wire = huggingface_replay_config.with_sub_route(HfRW::SubRoute.fireworks).chat("handle")
    ["override", "accounts/fireworks/models/override"].each do |model|
      request = HfRC::Request::CompletionRequest.new(chat_history: [HfRC::Message.user("q")], model: model)
      prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
      body = JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
      body["model"].as_s.should eq("accounts/fireworks/models/override")
      request.model.should eq(model)
    end
    request = HfRC::Request::CompletionRequest.new(chat_history: [HfRC::Message.user("q")], model: "typed", additional_params: JSON.parse(%({"model":"raw-unqualified"})))
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    body = JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
    body["model"].as_s.should eq("raw-unqualified")
  end

  it "uses native tool capability instead of the retired model-name tool ban" do
    configs = [huggingface_replay_config.with_sub_route(HfRW::SubRoute.fireworks), Crig::Providers::OpenAI::OpenAIConfig.with_key(HfRW::Dialects::OPENAI, "key")]
    configs.each do |config|
      wire = config.chat("gpt-6-astra")
      tools = [HfRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))]
      request = HfRC::Request::CompletionRequest.new(chat_history: [HfRC::Message.user("q")], tools: tools)
      prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
      body = JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
      body["tools"][0]["function"]["name"].as_s.should eq("lookup")
      body["model"].as_s.should eq(config.dialect.name == "huggingface" ? "accounts/fireworks/models/gpt-6-astra" : "gpt-6-astra")
    end
  end

  it "buffers valid scalar JSON fragments until the streamed call finishes" do
    wire = huggingface_replay_config.completion(HUGGINGFACE_REPLAY_MODEL)
    transport = WireSpecStreamTransport.new([
      chat_call(0, "call_1", "lookup", "1"),
      chat_call(0, nil, nil, "2"),
      chat_finish("tool_calls"),
      CHAT_DONE,
    ].map { |frame| Crig::HttpClient::WireFrame.text(frame) })
    response = Crig::Driver::Model.new(wire, transport).stream(HfRC::Request::CompletionRequest.new(chat_history: [HfRC::Message.user("q")])).finish
    calls = response.tool_calls
    calls.size.should eq(1)
    calls[0].provider.try(&.call_id).should eq("call_1")
    calls[0].function.arguments.should eq(JSON.parse("{}"))
    calls[0].function.invalid_arguments.should eq("12")
  end

  it "encodes native replay and model overrides through unary and streamed routed drivers" do
    [HfRW::SubRoute.hf_inference, HfRW::SubRoute.fireworks, HfRW::SubRoute.custom("custom")].each do |route|
      [false, true].each do |streaming|
        wire = huggingface_replay_config.with_sub_route(route).completion(HUGGINGFACE_REPLAY_MODEL)
        frame = %({"id":"reply","object":"chat.completion","model":"reported","choices":[{"index":0,"message":{"role":"assistant","content":"answer"},"finish_reason":"stop"}]})
        transport = WireSpecStreamTransport.new(stream_frames(frame))
        model = Crig::Driver::Model.new(wire, transport)
        turn = huggingface_replay_turn([huggingface_replay_text], model: "effective-model")
        request = HfRC::Request::CompletionRequest.new(preamble: "rules", chat_history: [HfRC::Message.user("q"), turn], model: "effective-model")
        response = streaming ? model.stream(request).finish : model.call(request)
        body = JSON.parse(String.new(transport.payloads.first.body.bytes || raise "body"))
        transport.payloads.first.request.resource.should eq("/v1/chat/completions")
        body["model"].as_s.should eq(route.kind.fireworks? ? "accounts/fireworks/models/effective-model" : "effective-model")
        body["messages"][0].should eq(JSON.parse(%({"role":"system","content":[{"type":"text","text":"rules"}]})))
        body["messages"][2].should eq(JSON.parse(%({"role":"assistant","content":"answer","vendor":"kept"})))
        response.origin.provider.should eq("huggingface")
        response.origin.model.should eq("effective-model")
        response.origin.response_model.should eq("reported")
      end
    end
  end
end
