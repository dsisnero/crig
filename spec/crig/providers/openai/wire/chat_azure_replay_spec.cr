require "../../../../spec_helper"

private alias AzRC = Crig::Completion
private alias AzRW = Crig::Providers::OpenAI::Wire

# Azure's registered Chat wire, built the way a host builds one: the account's
# endpoint, the API version every Azure route carries, and the deployment as
# the model.
private def azure_replay_wire(model : String = Crig::Providers::Azure::GPT_4O_MINI) : AzRW::Chat::ChatWire
  Crig::Providers::OpenAI::OpenAIConfig
    .with_key(AzRW::Dialects::AZURE, "azure-key")
    .with_base_url("https://example.openai.azure.com")
    .with_api_version("2025-04-01-preview")
    .chat(model)
end

private def azure_replay_tools
  [AzRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))]
end

private def azure_replay_turn(content : Array(AzRC::AssistantContent), model : String = Crig::Providers::Azure::GPT_4O_MINI, stop : AzRC::StopReason = AzRC::StopReason.stop)
  AzRC::Message.assistant(
    AzRC::AssistantMessage.new(content, AzRC::Origin.new("openai.chat", "azure.openai", model), stop)
  )
end

private def azure_replay_encoded(history : Array(AzRC::Message), wire = azure_replay_wire, model : String? = nil) : Crig::Wire::Encoded
  request = AzRC::Request::CompletionRequest.new(chat_history: history + [AzRC::Message.user("next")], model: model, tools: azure_replay_tools)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  wire.encode(prepared, Crig::Wire::Mode::Unary)
end

private def azure_replay_body(history : Array(AzRC::Message), wire = azure_replay_wire, model : String? = nil) : JSON::Any
  JSON.parse(String.new(azure_replay_encoded(history, wire, model).body.bytes || raise "body"))
end

describe "Azure OpenAI Chat target-aware replay" do
  it "attaches its replay policy to the configured wire and its routed descriptor" do
    wire = azure_replay_wire
    target = wire.describe.replay || raise "missing replay target"
    target.api.as_str.should eq("openai.chat")
    target.provider.should eq("azure.openai")
    target.model.should eq("gpt-4o-mini")
    target.call_id_slot.should eq("/id")
    AzRW::OpenAiWire.of(wire).describe.replay.should_not be_nil
  end

  it "keeps the deployment in the URL and the API version on the route" do
    encoded = azure_replay_encoded([AzRC::Message.user("q")])
    encoded.request.resource.should eq("/openai/deployments/gpt-4o-mini/chat/completions?api-version=2025-04-01-preview")
    JSON.parse(String.new(encoded.body.bytes || raise "body"))["model"].should eq(JSON::Any.new("gpt-4o-mini"))
  end

  it "keeps a whole non-composite call id that OpenAI cuts to 40" do
    target = azure_replay_wire.describe.replay || raise "target"
    long = "toolu_01ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghij"
    target.normalize_tool_call_id(long, "gpt-4o-mini", nil).should eq(long)
    target.normalize_tool_call_id("call_abc123", "gpt-4o-mini", nil).should eq("call_abc123")
    # A Responses `call|item` id joins its sanitized halves and hashes past 40
    # on the same rule as OpenAI's.
    target.normalize_tool_call_id("call_1|fc+ab/c", "gpt-4o-mini", nil).should eq("call_1_fc_ab_c")
    target.normalize_tool_call_id("call_abcdefghijklmnopqrstuvwxyz0123|fc_0123456789abcdefghijklmnopqrstuvwxyz", "gpt-4o-mini", nil).should eq("call_abcdefghijklmnopqrstuvwxyz_7gi8bx11")
  end

  it "pairs a foreign long call id with its result untouched" do
    long = "toolu_01ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghij"
    call = AzRC::ToolCall.from_wire(long, AzRC::ToolFunction.new("lookup", JSON.parse(%({"q":1}))))
    block = AzRC::AssistantContent.new(AzRC::AssistantContent::Kind::ToolCall, tool_call: call)
    result = AzRC::UserContent.new(AzRC::UserContent::Kind::ToolResult, tool_result: call.result([AzRC::ToolResultContent.text("found")]))
    body = azure_replay_body([AzRC::Message.user("q"), azure_replay_turn([block], "other", AzRC::StopReason.tool_use), AzRC::Message.user([result])])
    body["messages"][1]["tool_calls"][0]["id"].should eq(JSON::Any.new(long))
    body["messages"][2]["tool_call_id"].should eq(JSON::Any.new(long))
  end

  it "replays its own provider items and canonicalizes a foreign turn" do
    reasoning = AzRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"reasoning":"plan","reasoning_details":[{"signature":"signed"}]})))
    text = AzRC::AssistantContent.text("answer").with_native(JSON.parse(%({"audio":{"id":"audio_1"}})))
    body = azure_replay_body([AzRC::Message.user("q"), azure_replay_turn([reasoning, text])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer","audio":{"id":"audio_1"},"reasoning":"plan","reasoning_details":[{"signature":"signed"}]})))

    foreign = azure_replay_body([AzRC::Message.user("q"), azure_replay_turn([reasoning, AzRC::AssistantContent.text("answer")], "other")])
    foreign["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"plananswer"})))
    foreign.to_json.should_not contain("signed")
  end

  it "omits a failed turn and keeps the shared body construction" do
    body = azure_replay_body([AzRC::Message.user("q"), azure_replay_turn([AzRC::AssistantContent.text("failed")], stop: AzRC::StopReason.error("refused"))])
    body.to_json.should_not contain("failed")
    body["tools"][0]["function"]["name"].as_s.should eq("lookup")
  end

  it "downgrades media by OpenAI's own rule on the same deployment" do
    vision = azure_replay_body([AzRC::Message.user([AzRC::UserContent.image_url("https://example.invalid/image.png")])])
    vision.to_json.should contain("image_url")

    text_only = azure_replay_body(
      [AzRC::Message.user([AzRC::UserContent.image_url("https://example.invalid/image.png"), AzRC::UserContent.video_url("https://example.invalid/video.mp4")])],
      azure_replay_wire("o3-mini"),
    )
    text_only.to_json.should contain(AzRC::History::USER_IMAGE_OMITTED)
    text_only.to_json.should contain(AzRC::History::VIDEO_UNSENDABLE)
    text_only.to_json.should_not contain("image_url")
    text_only.to_json.should_not contain("video_url")
  end

  it "changes the body's model under a per-request override but not the deployment" do
    encoded = azure_replay_encoded([AzRC::Message.user("q")], model: "gpt-4.1-nano")
    encoded.request.resource.should eq("/openai/deployments/gpt-4o-mini/chat/completions?api-version=2025-04-01-preview")
    JSON.parse(String.new(encoded.body.bytes || raise "body"))["model"].should eq(JSON::Any.new("gpt-4.1-nano"))
  end

  it "uses prepared replay through the actual routed unary and streamed drivers" do
    [false, true].each do |streaming|
      wire = AzRW::OpenAiWire.of(azure_replay_wire)
      frame = %({"id":"reply","object":"chat.completion","model":"reported","choices":[{"index":0,"message":{"role":"assistant","content":"answer"},"finish_reason":"stop"}]})
      model = Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(stream_frames(frame)))
      request = AzRC::Request::CompletionRequest.new(chat_history: [AzRC::Message.user("q")], model: "override")
      response = streaming ? model.stream(request).finish : model.call(request)
      response.origin.api.as_str.should eq("openai.chat")
      response.origin.provider.should eq("azure.openai")
      response.origin.model.should eq("override")
      response.origin.response_model.should eq("reported")
      response.message.try(&.origin).should eq(response.origin)
    end
  end
end
