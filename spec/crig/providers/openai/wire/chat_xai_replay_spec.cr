require "../../../../spec_helper"

private alias XaRC = Crig::Completion
private alias XaRW = Crig::Providers::OpenAI::Wire

private XAI_REPLAY_MODEL = "grok-4.3"

# xAI's registered Chat wire, built the way a host builds one.
private def xai_replay_wire(model : String = XAI_REPLAY_MODEL) : XaRW::Chat::ChatWire
  Crig::Providers::OpenAI::OpenAIConfig
    .with_key(XaRW::Dialects::XAI, "xai-key")
    .chat(model)
end

private def xai_replay_turn(content : Array(XaRC::AssistantContent), model : String = XAI_REPLAY_MODEL, stop : XaRC::StopReason = XaRC::StopReason.stop)
  XaRC::Message.assistant(XaRC::AssistantMessage.new(content, XaRC::Origin.new("openai.chat", "xai", model), stop))
end

private def xai_replay_body(history : Array(XaRC::Message), wire = xai_replay_wire) : JSON::Any
  request = XaRC::Request::CompletionRequest.new(chat_history: history + [XaRC::Message.user("next")], tools: [XaRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))])
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

describe "xAI Chat target-aware replay" do
  it "attaches its replay policy to the configured Chat wire" do
    wire = xai_replay_wire
    target = wire.describe.replay || raise "missing replay target"
    target.api.as_str.should eq("openai.chat")
    target.provider.should eq("xai")
    target.model.should eq(XAI_REPLAY_MODEL)
    target.call_id_slot.should eq("/id")
  end

  it "keeps a whole non-composite call id and pairs its result" do
    long = "toolu_01ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghij"
    call = XaRC::ToolCall.from_wire(long, XaRC::ToolFunction.new("lookup", JSON.parse(%({"q":1}))))
    block = XaRC::AssistantContent.new(XaRC::AssistantContent::Kind::ToolCall, tool_call: call)
    result = XaRC::UserContent.new(XaRC::UserContent::Kind::ToolResult, tool_result: call.result([XaRC::ToolResultContent.text("found")]))
    body = xai_replay_body([XaRC::Message.user("q"), xai_replay_turn([block], "other", XaRC::StopReason.tool_use), XaRC::Message.user([result])])
    body["messages"][1]["tool_calls"][0]["id"].should eq(JSON::Any.new(long))
    body["messages"][2]["tool_call_id"].should eq(JSON::Any.new(long))
  end

  it "replays its own provider items and canonicalizes a foreign turn" do
    reasoning = XaRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"reasoning":"plan","reasoning_details":[{"signature":"signed"}]})))
    body = xai_replay_body([XaRC::Message.user("q"), xai_replay_turn([reasoning, XaRC::AssistantContent.text("answer")])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer","reasoning":"plan","reasoning_details":[{"signature":"signed"}]})))

    foreign = xai_replay_body([XaRC::Message.user("q"), xai_replay_turn([reasoning, XaRC::AssistantContent.text("answer")], "other")])
    foreign["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"plananswer"})))
    foreign.to_json.should_not contain("signed")
  end

  it "reads images on the Grok models its own rule names, and sends video" do
    vision = xai_replay_body([XaRC::Message.user([XaRC::UserContent.image_url("https://example.invalid/image.png")])], xai_replay_wire("grok-2-vision-1212"))
    vision.to_json.should contain("image_url")

    text_only = xai_replay_body([XaRC::Message.user([XaRC::UserContent.image_url("https://example.invalid/image.png")])], xai_replay_wire("grok-3"))
    text_only.to_json.should contain(XaRC::History::USER_IMAGE_OMITTED)
    text_only.to_json.should_not contain("image_url")

    video = xai_replay_body([XaRC::Message.user([XaRC::UserContent.video_url("https://example.invalid/video.mp4")])], xai_replay_wire("grok-2-vision-1212"))
    video.to_json.should contain("video_url")
    video.to_json.should_not contain(XaRC::History::VIDEO_UNSENDABLE)
  end

  it "uses prepared replay through the actual unary and streamed drivers" do
    [false, true].each do |streaming|
      wire = xai_replay_wire
      frame = %({"id":"reply","object":"chat.completion","model":"reported","choices":[{"index":0,"message":{"role":"assistant","content":"answer"},"finish_reason":"stop"}]})
      model = Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(stream_frames(frame)))
      request = XaRC::Request::CompletionRequest.new(chat_history: [XaRC::Message.user("q")], model: "grok-4.3-mini")
      response = streaming ? model.stream(request).finish : model.call(request)
      response.origin.api.as_str.should eq("openai.chat")
      response.origin.provider.should eq("xai")
      response.origin.model.should eq("grok-4.3-mini")
      response.origin.response_model.should eq("reported")
      response.message.try(&.origin).should eq(response.origin)
    end
  end
end
