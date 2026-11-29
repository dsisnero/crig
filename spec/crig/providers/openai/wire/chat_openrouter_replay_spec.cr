require "../../../../spec_helper"

private alias OrRC = Crig::Completion
private alias OrRW = Crig::Providers::OpenAI::Wire

private OPENROUTER_REPLAY_MODEL = "openai/gpt-5.2"

private def openrouter_replay_config
  Crig::Providers::OpenAI::OpenAIConfig.with_key(OrRW::Dialects::OPENROUTER, "openrouter-key")
end

private def openrouter_replay_turn(content : Array(OrRC::AssistantContent), provider : String = "openrouter", model : String = OPENROUTER_REPLAY_MODEL, stop : OrRC::StopReason = OrRC::StopReason.stop)
  OrRC::Message.assistant(OrRC::AssistantMessage.new(content, OrRC::Origin.new("openai.chat", provider, model), stop))
end

private def openrouter_replay_reasoning(field : String = "reasoning")
  OrRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"#{field}":"plan","reasoning_details":[{"type":"reasoning.encrypted","id":"r1","format":"openai-responses-v1","index":2,"data":"signed"}]})))
end

private def openrouter_replay_tools
  [OrRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))]
end

private def openrouter_replay_body(
  history : Array(OrRC::Message),
  model : String = OPENROUTER_REPLAY_MODEL,
  tools = [] of OrRC::ToolDefinition,
  additional : JSON::Any? = nil,
  cached : Bool = false,
) : JSON::Any
  wire = openrouter_replay_config.chat(model)
  wire = wire.with_prompt_caching if cached
  request = OrRC::Request::CompletionRequest.new(chat_history: history, tools: tools, additional_params: additional)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

describe "OpenRouter Chat target-aware replay" do
  it "attaches the shared target to configured and routed wires including the legacy cache flag" do
    config = openrouter_replay_config
    [config.chat(OPENROUTER_REPLAY_MODEL).describe, config.completion(OPENROUTER_REPLAY_MODEL).describe,
     config.chat(OPENROUTER_REPLAY_MODEL).with_prompt_caching.describe, config.completion(OPENROUTER_REPLAY_MODEL).with_prompt_caching.describe].each do |descriptor|
      target = descriptor.replay || raise "missing replay target"
      target.should be_a(OrRW::Chat::ReplayTarget)
      target.api.as_str.should eq("openai.chat")
      target.provider.should eq("openrouter")
      target.model.should eq(OPENROUTER_REPLAY_MODEL)
    end
  end

  it "keeps own native reasoning and encrypted details while canonicalizing foreign and omitting failed turns" do
    own = openrouter_replay_turn([openrouter_replay_reasoning, OrRC::AssistantContent.text("answer")])
    body = openrouter_replay_body([OrRC::Message.user("q"), own])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer","reasoning":"plan","reasoning_details":[{"type":"reasoning.encrypted","id":"r1","format":"openai-responses-v1","index":2,"data":"signed"}]})))
    foreign = openrouter_replay_turn([openrouter_replay_reasoning, OrRC::AssistantContent.text("answer")], provider: "other")
    failed = openrouter_replay_turn([OrRC::AssistantContent.text("failed")], stop: OrRC::StopReason.error("refused"))
    body = openrouter_replay_body([OrRC::Message.user("q"), foreign, failed])
    body["messages"].as_a.size.should eq(2)
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"plananswer"})))
  end

  it "keeps an edited reasoning block's field without stale encrypted details" do
    original = openrouter_replay_reasoning.reasoning || raise "reasoning"
    edited = OrRC::Reasoning.new("edited")
    edited.native = original.native
    block = OrRC::AssistantContent.new(OrRC::AssistantContent::Kind::Reasoning, reasoning: edited)
    body = openrouter_replay_body([OrRC::Message.user("q"), openrouter_replay_turn([block, OrRC::AssistantContent.text("answer")])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer","reasoning":"edited"})))
  end

  it "uses the vendor model's reasoning field without a global rename even with caching enabled" do
    [false, true].each do |cached|
      turn = openrouter_replay_turn([OrRC::AssistantContent.reasoning("plan"), OrRC::AssistantContent.text("answer")], model: "moonshotai/kimi-k3")
      body = openrouter_replay_body([OrRC::Message.user("q"), turn], model: "moonshotai/kimi-k3", cached: cached)
      body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer","reasoning_content":"plan"})))
    end
  end

  it "pairs whole foreign and composite tool ids using the shared identity mapping" do
    {"toolu_01ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghij" => "toolu_01ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghij", "call_a|item_b" => "call_a_item_b"}.each do |original, normalized|
      block = OrRC::AssistantContent.tool_call(original, "lookup", JSON.parse(%({"q":1})))
      call = block.tool_call || raise "call"
      result = OrRC::UserContent.new(OrRC::UserContent::Kind::ToolResult, tool_result: call.result([OrRC::ToolResultContent.text("found")]))
      body = openrouter_replay_body([OrRC::Message.user("q"), openrouter_replay_turn([block], provider: "other"), OrRC::Message.user([result])], tools: openrouter_replay_tools)
      body["messages"][1]["tool_calls"][0]["id"].as_s.should eq(normalized)
      body["messages"][2]["tool_call_id"].as_s.should eq(normalized)
    end
  end

  it "uses the routed model's image rule while preserving image detail and linked media" do
    image = OrRC::UserContent.image_url("https://example.invalid/a.png", detail: OrRC::ImageDetail::High)
    body = openrouter_replay_body([OrRC::Message.user([image])], model: "z-ai/glm-4.5v")
    body["messages"][0]["content"][0]["image_url"].should eq(JSON.parse(%({"url":"https://example.invalid/a.png","detail":"high"})))
    body = openrouter_replay_body([OrRC::Message.user([image])], model: "z-ai/glm-4.6")
    body.to_json.should contain(OrRC::History::USER_IMAGE_OMITTED)
    body.to_json.should_not contain("image_url")
    body = openrouter_replay_body([OrRC::Message.user([
      OrRC::UserContent.document_url("https://example.invalid/a.pdf", OrRC::DocumentMediaType::PDF),
      OrRC::UserContent.video_url("https://example.invalid/a.mp4"),
    ])])
    body.to_json.should contain("https://example.invalid/a.pdf")
    body.to_json.should contain("https://example.invalid/a.mp4")
    body.to_json.should_not contain(OrRC::History::DOCUMENT_UNSENDABLE)
    body.to_json.should_not contain(OrRC::History::VIDEO_UNSENDABLE)
  end

  it "preserves unknown native provider parts" do
    item = JSON.parse(%({"type":"future_part","payload":{"signed":"kept"}}))
    block = OrRC::AssistantContent.opaque(OrRC::Opaque.new(item, replay: true))
    body = openrouter_replay_body([OrRC::Message.user("q"), openrouter_replay_turn([block])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":[{"type":"future_part","payload":{"signed":"kept"}}]})))
  end

  it "leaves raw merged messages and routing preferences unchanged" do
    messages = JSON.parse(%([{"role":"assistant","reasoning_content":"vendor","content":[{"type":"image_url","image_url":{"url":"https://example.invalid/raw.png","detail":"high"}}]}]))
    provider = JSON.parse(%({"order":["first","second"],"allow_fallbacks":false}))
    body = openrouter_replay_body([OrRC::Message.user("q")], additional: JSON.parse(%({"messages":#{messages.to_json},"provider":#{provider.to_json}})))
    body["messages"].should eq(messages)
    body["provider"].should eq(provider)
  end

  it "uses native replay and model overrides in both routed driver paths while retaining the deferred cache marker" do
    [false, true].each do |streaming|
      [false, true].each do |cached|
        wire = openrouter_replay_config.completion(OPENROUTER_REPLAY_MODEL)
        wire = wire.with_prompt_caching if cached
        frame = %({"id":"reply","object":"chat.completion","model":"reported","choices":[{"index":0,"message":{"role":"assistant","content":"answer"},"finish_reason":"stop"}]})
        transport = WireSpecStreamTransport.new(stream_frames(frame))
        model = Crig::Driver::Model.new(wire, transport)
        turn = openrouter_replay_turn([openrouter_replay_reasoning("reasoning_content"), OrRC::AssistantContent.text("prior")], model: "moonshotai/kimi-k3")
        request = OrRC::Request::CompletionRequest.new(preamble: "be brief", chat_history: [OrRC::Message.user("q"), turn], model: "moonshotai/kimi-k3")
        response = streaming ? model.stream(request).finish : model.call(request)
        body = JSON.parse(String.new(transport.payloads.first.body.bytes || raise "body"))
        body["model"].as_s.should eq("moonshotai/kimi-k3")
        body["messages"][2].should eq(JSON.parse(%({"role":"assistant","content":"prior","reasoning_content":"plan","reasoning_details":[{"type":"reasoning.encrypted","id":"r1","format":"openai-responses-v1","index":2,"data":"signed"}]})))
        system = body["messages"][0]["content"].as_a.first
        system["text"].as_s.should eq("be brief")
        if cached
          system["cache_control"].should eq(JSON.parse(%({"type":"ephemeral"})))
        else
          system.as_h.has_key?("cache_control").should be_false
        end
        response.origin.provider.should eq("openrouter")
        response.origin.model.should eq("moonshotai/kimi-k3")
        response.origin.response_model.should eq("reported")
      end
    end
  end
end
