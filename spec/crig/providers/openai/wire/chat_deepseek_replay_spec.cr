require "../../../../spec_helper"

private alias DsRC = Crig::Completion
private alias DsRW = Crig::Providers::OpenAI::Wire

private DEEPSEEK_REPLAY_MODEL = "deepseek-v4-flash"

private def deepseek_replay_config
  Crig::Providers::OpenAI::OpenAIConfig.with_key(DsRW::Dialects::DEEPSEEK, "deepseek-key")
end

private def deepseek_replay_turn(content : Array(DsRC::AssistantContent), provider : String = "deepseek", model : String = DEEPSEEK_REPLAY_MODEL, stop : DsRC::StopReason = DsRC::StopReason.stop)
  DsRC::Message.assistant(DsRC::AssistantMessage.new(content, DsRC::Origin.new("openai.chat", provider, model), stop))
end

private def deepseek_replay_tools
  [DsRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))]
end

private def deepseek_replay_body(
  history : Array(DsRC::Message),
  model : String = DEEPSEEK_REPLAY_MODEL,
  tools = [] of DsRC::ToolDefinition,
  choice : DsRC::ToolChoice? = nil,
  additional : JSON::Any? = nil,
) : JSON::Any
  wire = deepseek_replay_config.chat(model)
  request = DsRC::Request::CompletionRequest.new(chat_history: history, tools: tools, tool_choice: choice, additional_params: additional)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

private def deepseek_replay_reasoning
  DsRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"reasoning_content":"plan","reasoning_details":[{"signature":"signed"}]})))
end

describe "DeepSeek Chat target-aware replay" do
  it "attaches the shared replay target on configured and routed descriptors" do
    config = deepseek_replay_config
    [config.chat(DEEPSEEK_REPLAY_MODEL).describe, config.completion(DEEPSEEK_REPLAY_MODEL).describe].each do |descriptor|
      target = descriptor.replay || raise "missing replay target"
      target.api.as_str.should eq("openai.chat")
      target.provider.should eq("deepseek")
      target.model.should eq(DEEPSEEK_REPLAY_MODEL)
      target.should be_a(DsRW::Chat::ReplayTarget)
      target.as(DsRW::Chat::ReplayTarget).reasoning_field(DEEPSEEK_REPLAY_MODEL).should eq("reasoning_content")
    end
  end

  it "preserves own native reasoning and canonicalizes foreign turns while omitting failed turns" do
    own = deepseek_replay_turn([deepseek_replay_reasoning, DsRC::AssistantContent.text("answer")])
    body = deepseek_replay_body([DsRC::Message.user("q"), own])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer","reasoning_content":"plan","reasoning_details":[{"signature":"signed"}]})))

    foreign = deepseek_replay_turn([deepseek_replay_reasoning, DsRC::AssistantContent.text("answer")], provider: "other")
    failed = deepseek_replay_turn([DsRC::AssistantContent.text("failed")], stop: DsRC::StopReason.error("refused"))
    body = deepseek_replay_body([DsRC::Message.user("q"), foreign, failed])
    body["messages"].as_a.size.should eq(2)
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"plananswer","reasoning_content":""})))
  end

  it "rebuilds an edited reasoning block with its field and without stale signed details" do
    original = deepseek_replay_reasoning.reasoning || raise "reasoning"
    edited = DsRC::Reasoning.new("edited")
    edited.native = original.native
    block = DsRC::AssistantContent.new(DsRC::AssistantContent::Kind::Reasoning, reasoning: edited)
    body = deepseek_replay_body([DsRC::Message.user("q"), deepseek_replay_turn([block, DsRC::AssistantContent.text("answer")])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer","reasoning_content":"edited"})))
  end

  it "pairs whole foreign call ids and supplies empty reasoning without legacy content or index fields" do
    long = "toolu_01ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghij"
    block = DsRC::AssistantContent.tool_call(long, "lookup", JSON.parse(%({"q":1})))
    call = block.tool_call || raise "call"
    result = DsRC::UserContent.new(DsRC::UserContent::Kind::ToolResult, tool_result: call.result([DsRC::ToolResultContent.text("found")]))
    body = deepseek_replay_body([
      DsRC::Message.user("q"), deepseek_replay_turn([block], provider: "other"), DsRC::Message.user([result]),
    ], tools: deepseek_replay_tools)
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","reasoning_content":"","tool_calls":[{"id":"#{long}","type":"function","function":{"name":"lookup","arguments":"{\\"q\\":1}"}}]})))
    body["messages"][2]["tool_call_id"].as_s.should eq(long)
  end

  it "downgrades images audio video and binary documents through the text-only policy" do
    body = deepseek_replay_body([DsRC::Message.user([
      DsRC::UserContent.image_url("https://example.invalid/image.png"),
      DsRC::UserContent.audio_base64("AAAA", DsRC::AudioMediaType::WAV),
      DsRC::UserContent.video_url("https://example.invalid/video.mp4"),
      DsRC::UserContent.document_base64("AAAA", DsRC::DocumentMediaType::PDF),
    ])])
    encoded = body.to_json
    [DsRC::History::USER_IMAGE_OMITTED, DsRC::History::AUDIO_UNSENDABLE, DsRC::History::VIDEO_UNSENDABLE, DsRC::History::DOCUMENT_UNSENDABLE].each do |placeholder|
      encoded.should contain(placeholder)
    end
    encoded.should_not contain("https://example.invalid")
    encoded.should_not contain("AAAA")
  end

  it "drops forced choices only when the merged model and thinking mode enable thinking" do
    ["deepseek-chat", DEEPSEEK_REPLAY_MODEL].each do |model|
      [nil, "enabled", "DiSaBlEd"].each do |mode|
        additional = mode ? JSON.parse(%({"thinking":{"type":"#{mode}"}})) : nil
        [DsRC::ToolChoice.required, DsRC::ToolChoice.specific(["lookup"])].each do |choice|
          body = deepseek_replay_body([DsRC::Message.user("q")], model: model, tools: deepseek_replay_tools, choice: choice, additional: additional)
          thinking = mode ? mode != "DiSaBlEd" : model != "deepseek-chat"
          if thinking
            body.as_h.has_key?("tool_choice").should be_false
          elsif choice.required?
            body["tool_choice"].as_s.should eq("required")
          else
            body["tool_choice"].should eq(JSON.parse(%({"type":"function","function":{"name":"lookup"}})))
          end
        end
      end
    end
  end

  it "uses the final merged model and leaves raw message content and call fields untouched" do
    messages = JSON.parse(%([{"role":"assistant","content":[{"type":"text","text":"raw"}],"tool_calls":[{"id":"raw_call","type":"function","function":{"name":"lookup","arguments":"{}"}}]}]))
    additional = JSON.parse(%({"model":"deepseek-chat","messages":#{messages.to_json}}))
    body = deepseek_replay_body([DsRC::Message.user("q")], tools: deepseek_replay_tools, choice: DsRC::ToolChoice.required, additional: additional)
    body["tool_choice"].as_s.should eq("required")
    body["messages"].should eq(messages)
  end

  it "uses native replay in encoded unary and streamed routed-driver requests with model overrides" do
    [false, true].each do |streaming|
      wire = deepseek_replay_config.completion(DEEPSEEK_REPLAY_MODEL)
      frame = %({"id":"reply","object":"chat.completion","model":"reported","choices":[{"index":0,"message":{"role":"assistant","content":"answer"},"finish_reason":"stop"}]})
      transport = WireSpecStreamTransport.new(stream_frames(frame))
      model = Crig::Driver::Model.new(wire, transport)
      turn = deepseek_replay_turn([deepseek_replay_reasoning, DsRC::AssistantContent.text("prior")], model: "deepseek-v4-pro")
      request = DsRC::Request::CompletionRequest.new(chat_history: [DsRC::Message.user("q"), turn], model: "deepseek-v4-pro")
      response = streaming ? model.stream(request).finish : model.call(request)
      body = JSON.parse(String.new(transport.payloads.first.body.bytes || raise "body"))
      body["model"].as_s.should eq("deepseek-v4-pro")
      body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"prior","reasoning_content":"plan","reasoning_details":[{"signature":"signed"}]})))
      response.origin.provider.should eq("deepseek")
      response.origin.model.should eq("deepseek-v4-pro")
      response.origin.response_model.should eq("reported")
    end
  end
end
