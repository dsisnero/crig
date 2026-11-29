require "../../../../spec_helper"

private alias PxRC = Crig::Completion
private alias PxRW = Crig::Providers::OpenAI::Wire

private PERPLEXITY_REPLAY_MODEL = "sonar-pro"

private def perplexity_replay_config
  Crig::Providers::OpenAI::OpenAIConfig.with_key(PxRW::Dialects::PERPLEXITY, "perplexity-key")
end

private def perplexity_replay_turn(content : Array(PxRC::AssistantContent), provider : String = "perplexity", model : String = PERPLEXITY_REPLAY_MODEL, stop : PxRC::StopReason = PxRC::StopReason.stop)
  PxRC::Message.assistant(PxRC::AssistantMessage.new(content, PxRC::Origin.new("openai.chat", provider, model), stop))
end

private def perplexity_replay_text
  PxRC::AssistantContent.text("answer").with_native(JSON.parse(%({"vendor":"kept"})))
end

private def perplexity_replay_body(
  history : Array(PxRC::Message),
  model : String = PERPLEXITY_REPLAY_MODEL,
  tools = [] of PxRC::ToolDefinition,
  choice : PxRC::ToolChoice? = nil,
  additional : JSON::Any? = nil,
) : JSON::Any
  wire = perplexity_replay_config.chat(model)
  request = PxRC::Request::CompletionRequest.new(chat_history: history, tools: tools, tool_choice: choice, additional_params: additional)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

describe "Perplexity Chat target-aware replay" do
  it "attaches the shared replay target to configured and routed descriptors" do
    config = perplexity_replay_config
    [config.chat(PERPLEXITY_REPLAY_MODEL).describe, config.completion(PERPLEXITY_REPLAY_MODEL).describe].each do |descriptor|
      target = descriptor.replay || raise "missing replay target"
      target.should be_a(PxRW::Chat::ReplayTarget)
      target.api.as_str.should eq("openai.chat")
      target.provider.should eq("perplexity")
      target.model.should eq(PERPLEXITY_REPLAY_MODEL)
      target.accepts(PERPLEXITY_REPLAY_MODEL).tools?.should be_false
    end
  end

  it "replays own native fields while canonicalizing foreign turns and omitting failed turns" do
    own = perplexity_replay_turn([perplexity_replay_text])
    body = perplexity_replay_body([PxRC::Message.user("q"), own])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer","vendor":"kept"})))
    foreign = perplexity_replay_turn([perplexity_replay_text], provider: "other")
    failed = perplexity_replay_turn([PxRC::AssistantContent.text("failed")], stop: PxRC::StopReason.error("refused"))
    body = perplexity_replay_body([PxRC::Message.user("q"), foreign, failed])
    body["messages"].as_a.size.should eq(2)
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer"})))
  end

  it "rebuilds stale text without replaying its old provider fields" do
    original = perplexity_replay_text.text || raise "text"
    edited = PxRC::Text.new("edited")
    edited.native = original.native
    block = PxRC::AssistantContent.new(PxRC::AssistantContent::Kind::Text, text: edited)
    body = perplexity_replay_body([PxRC::Message.user("q"), perplexity_replay_turn([block])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"edited"})))
  end

  it "keeps consecutive assistant turns and later system messages in place" do
    body = perplexity_replay_body([
      PxRC::Message.system("leading"), PxRC::Message.user("q"),
      perplexity_replay_turn([PxRC::AssistantContent.text("first")]),
      perplexity_replay_turn([PxRC::AssistantContent.text("second")]),
      PxRC::Message.system("later"), PxRC::Message.user("r"),
    ])
    body["messages"].should eq(JSON.parse(%([
      {"role":"system","content":"leading"},{"role":"user","content":"q"},
      {"role":"assistant","content":"first"},{"role":"assistant","content":"second"},
      {"role":"system","content":"later"},{"role":"user","content":"r"}
    ])))
  end

  it "flattens only tagged text arrays and otherwise preserves raw roles fields and empty turns" do
    messages = JSON.parse(%([
      {"role":"user","name":"named","content":[{"type":"text","text":"first"},{"type":"text"},{"type":"text","text":4},{"type":"text","refusal":"ignored"},{"type":"text","text":"last"}]},
      {"role":"assistant","content":[{"type":"text","text":"text"},{"type":"refusal","refusal":"no"}],"reasoning_content":"kept","tool_calls":[{"id":"raw"}]},
      {"role":"tool","tool_call_id":"raw","content":"result"},
      {"role":"assistant","content":[{"type":"future","text":"keep array"}],"vendor":"kept"},
      {"role":"assistant","content":[],"name":"empty"},
      {"role":"assistant","content":{"type":"text","text":"keep object"}},
      {"role":"assistant","reasoning_content":"no content"}
    ]))
    expected = JSON.parse(messages.to_json)
    expected[0].as_h["content"] = JSON::Any.new("first\nlast")
    expected[4].as_h["content"] = JSON::Any.new("")
    body = perplexity_replay_body([PxRC::Message.user("q")], additional: JSON.parse(%({"messages":#{messages.to_json}})))
    body["messages"].should eq(expected)
  end

  it "projects paired tool calls and results into exact text without advertising tools" do
    block = PxRC::AssistantContent.tool_call("call_foreign", "lookup", JSON.parse(%({"q":1})))
    call = block.tool_call || raise "call"
    result = PxRC::UserContent.new(PxRC::UserContent::Kind::ToolResult, tool_result: call.result([PxRC::ToolResultContent.text("found")]))
    tools = [PxRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))]
    body = perplexity_replay_body([PxRC::Message.user("q"), perplexity_replay_turn([block], provider: "other"), PxRC::Message.user([result])], tools: tools, choice: PxRC::ToolChoice.required)
    body["messages"].should eq(JSON.parse(%([
      {"role":"user","content":"q"},
      {"role":"assistant","content":"[called tool lookup with {\\"q\\":1}]"},
      {"role":"user","content":"[tool lookup result] found"}
    ])))
    body.as_h.has_key?("tools").should be_false
    body.as_h.has_key?("tool_choice").should be_false
  end

  it "uses the model image rule while downgrading unsupported audio video and documents" do
    image = PxRC::UserContent.image_url("https://example.invalid/a.png", detail: PxRC::ImageDetail::High)
    body = perplexity_replay_body([PxRC::Message.user([image])])
    body["messages"][0]["content"][0]["image_url"].should eq(JSON.parse(%({"url":"https://example.invalid/a.png","detail":"high"})))
    body = perplexity_replay_body([PxRC::Message.user([image])], model: "sonar")
    body.to_json.should contain(PxRC::History::USER_IMAGE_OMITTED)
    body.to_json.should_not contain("image_url")
    body = perplexity_replay_body([PxRC::Message.user([
      PxRC::UserContent.audio_base64("AAAA", PxRC::AudioMediaType::WAV),
      PxRC::UserContent.video_url("https://example.invalid/a.mp4"),
      PxRC::UserContent.document_base64("AAAA", PxRC::DocumentMediaType::PDF),
    ])])
    [PxRC::History::AUDIO_UNSENDABLE, PxRC::History::VIDEO_UNSENDABLE, PxRC::History::DOCUMENT_UNSENDABLE].each do |placeholder|
      body.to_json.should contain(placeholder)
    end
    body.to_json.should_not contain("AAAA")
    body.to_json.should_not contain("https://example.invalid")
  end

  it "encodes native replay and effective model overrides on both routed driver paths" do
    [false, true].each do |streaming|
      wire = perplexity_replay_config.completion(PERPLEXITY_REPLAY_MODEL)
      frame = %({"id":"reply","object":"chat.completion","model":"reported","choices":[{"index":0,"message":{"role":"assistant","content":"answer"},"finish_reason":"stop"}]})
      transport = WireSpecStreamTransport.new(stream_frames(frame))
      model = Crig::Driver::Model.new(wire, transport)
      turn = perplexity_replay_turn([perplexity_replay_text], model: "sonar-reasoning-pro")
      request = PxRC::Request::CompletionRequest.new(preamble: "rules", chat_history: [PxRC::Message.user("q"), turn], model: "sonar-reasoning-pro")
      response = streaming ? model.stream(request).finish : model.call(request)
      body = JSON.parse(String.new(transport.payloads.first.body.bytes || raise "body"))
      body["model"].as_s.should eq("sonar-reasoning-pro")
      body["messages"][0].should eq(JSON.parse(%({"role":"system","content":"rules"})))
      body["messages"][2].should eq(JSON.parse(%({"role":"assistant","content":"answer","vendor":"kept"})))
      body.as_h.has_key?("stream_options").should be_false
      response.origin.provider.should eq("perplexity")
      response.origin.model.should eq("sonar-reasoning-pro")
      response.origin.response_model.should eq("reported")
    end
  end
end
