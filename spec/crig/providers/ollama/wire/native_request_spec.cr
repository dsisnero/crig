require "../../../../support/ollama_native"

private alias OR = OllamaNative
private alias OC = Crig::Completion

describe "pinned Ollama native requests" do
  it "places think, keep_alive, num_ctx, temperature and num_predict exactly" do
    request = OC::Request::CompletionRequest.new(chat_history: [OC::Message.system("You are a helpful assistant."), OC::Message.user("What is 2 + 2?")], temperature: 0.7, max_tokens: 1024_i64,
      additional_params: JSON.parse(%({"think":true,"keep_alive":"-1m","num_ctx":4096})))
    OR.sent(request, OR.wire("qwen3:8b")).should eq(JSON.parse(%({"model":"qwen3:8b","messages":[{"role":"system","content":"You are a helpful assistant."},{"role":"user","content":"What is 2 + 2?"}],"options":{"temperature":0.7,"num_predict":1024,"num_ctx":4096},"stream":false,"think":true,"keep_alive":"-1m"})))
  end

  it "maps portable reasoning and sampling while raw reasoning_effort stays an option" do
    options = OC::Options::GenerationOptions
    {OC::Options::Reasoning.off => JSON::Any.new(false), OC::Options::Reasoning.effort(OC::Options::Effort::Medium) => JSON::Any.new("medium"), OC::Options::Reasoning.effort(OC::Options::Effort::Max) => JSON::Any.new("max")}.each do |reasoning, expected|
      request = OC::Request::CompletionRequest.new(chat_history: [OC::Message.user("hi")], options: options.new.reasoning(reasoning))
      OR.sent(request)["think"].should eq(expected)
    end
    request = OC::Request::CompletionRequest.new(chat_history: [OC::Message.user("hi")], options: options.new.top_p(0.4).seed(3_u64).stop(["END"]), additional_params: JSON.parse(%({"reasoning_effort":"high"})))
    OR.sent(request)["options"].should eq(JSON.parse(%({"top_p":0.4,"seed":3,"stop":["END"],"reasoning_effort":"high"})))
    OR.sent(request).as_h.has_key?("think").should be_false
  end

  it "sends current native thinking, images, calls and mixed tool results exactly" do
    message = JSON.parse(%({"role":"assistant","content":"Checking.","thinking":"look it up","tool_calls":[{"id":"call_1","function":{"name":"lookup","arguments":{"q":"png"}}}]}))
    response = OR.decode([OR.whole(message)])
    call = response.tool_calls.first
    saved = OC::Message.from_json((response.message || raise "message").to_json)
    user = OC::Message.user([OC::UserContent.text("What is this?"), OC::UserContent.image_base64("aW1hZ2U=", OC::ImageMediaType::PNG)])
    result = OC::UserContent.new(OC::UserContent::Kind::ToolResult, tool_result: call.result([OC::ToolResultContent.text("a"), OC::ToolResultContent.json(JSON.parse(%({"b":1})))]))
    mixed = OC::Message.user([result, OC::UserContent.text("thanks")])
    request = OC::Request::CompletionRequest.new(chat_history: [OC::Message.system("Be brief."), user, saved, mixed], tools: [OR.tool])
    OR.sent(request)["messages"].should eq(JSON.parse(%([{"role":"system","content":"Be brief."},{"role":"user","content":"What is this?","images":["aW1hZ2U="]},{"role":"assistant","content":"Checking.","thinking":"look it up","tool_calls":[{"id":"call_1","function":{"name":"lookup","arguments":{"q":"png"}}}]},{"role":"tool","content":#{"a\n{\"b\":1}".to_json},"tool_name":"lookup","tool_call_id":"call_1"},{"role":"user","content":"thanks"}])))
  end

  it "preserves current call items and rebuilds edited or foreign turns canonically" do
    item = JSON.parse(%({"id":"call_9","function":{"index":3,"name":"lookup","arguments":{"q":"x"}}}))
    response = OR.decode([OR.whole(JSON::Any.new({"tool_calls" => JSON::Any.new([item])}))])
    saved = OC::Message.from_json((response.message || raise "message").to_json)
    call = response.tool_calls.first
    request = OC::Request::CompletionRequest.new(chat_history: [OC::Message.user("first"), saved, OC::Message.from(call.result([OC::ToolResultContent.text("found")]))], tools: [OR.tool])
    OR.sent(request)["messages"][1]["tool_calls"].should eq(JSON::Any.new([item]))
    foreign = OR.sent(request, OR.wire("another-model"))["messages"][1]["tool_calls"][0]
    foreign["function"].as_h.has_key?("index").should be_false
    foreign["function"]["arguments"].should eq(JSON.parse(%({"q":"x"})))
    (saved.content.first.as(OC::AssistantContent).tool_call || raise "call").function.arguments.as_h["q"] = JSON::Any.new("edited")
    edited = OR.sent(request)["messages"][1]["tool_calls"][0]
    edited["function"]["arguments"]["q"].as_s.should eq("edited")
    edited["function"].as_h.has_key?("index").should be_false
  end

  it "downgrades foreign reasoning to visible text and uses native provenance rather than issuer" do
    message = OC::Message.assistant(OC::AssistantMessage.new([OC::AssistantContent.reasoning("theirs"), OC::AssistantContent.text("Answer.")]))
    request = OC::Request::CompletionRequest.new(chat_history: [OC::Message.user("first"), message])
    encoded = OR.sent(request)["messages"][1]
    encoded.as_h.has_key?("thinking").should be_false
    encoded["content"].as_s.should contain("theirs")
    encoded["content"].as_s.should contain("Answer.")
  end

  it "reports the native media and message policy" do
    target = OR.wire.replay_target
    accepts = target.accepts(OR::MODEL)
    accepts.user_images?.should be_true
    accepts.tool_result_images?.should be_false
    accepts.assistant_images?.should be_false
    accepts.tools?.should be_true
    target.call_id_slot.should eq("/id")
    image = OC::Image.new(data: OC::DocumentSourceKind.base64("aW1hZ2U="), media_type: OC::ImageMediaType::PNG)
    target.encodes(OR::MODEL, OC::History::Media.new(image, OC::History::Place::User)).should be_true
    target.encodes(OR::MODEL, OC::History::Media.new(image, OC::History::Place::ToolResult)).should be_false
    target.sends_alone?(OC::AssistantContent.text("")).should be_false
    target.sends_alone?(OC::AssistantContent.reasoning("r")).should be_true
  end

  it "refuses unprepared unsupported content and empty requests" do
    [OC::UserContent.image_url("https://example.com/a", OC::ImageMediaType::PNG), OC::UserContent.audio_url("https://example.com/a"), OC::UserContent.video_url("https://example.com/v")].each do |part|
      request = OC::Request::CompletionRequest.new(chat_history: [OC::Message.user([part])])
      expect_raises(Crig::EncodeError, /Ollama chat cannot carry/) { OR.wire.encode(request, Crig::Wire::Mode::Unary) }
    end
    empty = OC::Request::CompletionRequest.new(chat_history: [] of OC::Message)
    expect_raises(Crig::EncodeError, /no messages/) { OR.wire.encode(empty, Crig::Wire::Mode::Unary) }
  end
end

describe "Ollama native unprepared refusal originals" do
  it "rejects non-text documents and tool-result images before transport" do
    parts = [OC::UserContent.document_url("https://example.com/a"), OC::UserContent.new(OC::UserContent::Kind::ToolResult, tool_result: OC::ToolResult.new(Crig::Completion::CallId.from_wire("call_1"), "lookup", [OC::ToolResultContent.image_base64("aGk=", OC::ImageMediaType::PNG)]))]
    parts.each do |part|
      request = OC::Request::CompletionRequest.new(chat_history: [OC::Message.user(part)])
      expect_raises(Crig::EncodeError, /Ollama chat cannot carry/) { OR.wire.encode(request, Crig::Wire::Mode::Unary) }
    end
  end
end

describe "Ollama generation refusal policy" do
  it "rejects unsupported native efforts and budgets while Compatibility maps all efforts" do
    options = OC::Options::GenerationOptions
    {OC::Options::Effort::Low => "low", OC::Options::Effort::High => "high"}.each do |effort, spelling|
      request = OC::Request::CompletionRequest.new(chat_history: [OC::Message.user("hi")], options: options.new.reasoning(effort))
      body = OR.sent(request, OR::W::OllamaConfig.new.completion("qwen3"))
      body["reasoning_effort"].as_s.should eq(spelling)
      body.as_h.has_key?("think").should be_false
    end
    request = OC::Request::CompletionRequest.new(chat_history: [OC::Message.user("hi")], options: options.new.reasoning(OC::Options::Reasoning.budget(200_i64)))
    expect_raises(Crig::EncodeError, /thinking level, not a budget/) { OR.sent(request) }
    expect_raises(Crig::EncodeError, /effort level, not a budget/) { OR.sent(request, OR::W::OllamaConfig.new.completion("qwen3")) }
    request = OC::Request::CompletionRequest.new(chat_history: [OC::Message.user("hi")], options: options.new.cache(OC::Options::CacheRetention::None))
    OR.sent(request).as_h.has_key?("cache").should be_false
    expect_raises(Crig::EncodeError) { OR.sent(request, OR::W::OllamaConfig.new.completion("qwen3")) }
    request = OC::Request::CompletionRequest.new(chat_history: [OC::Message.user("hi")], options: options.new.cache(OC::Options::CacheRetention::Short))
    expect_raises(Crig::EncodeError, /keep_alive/) { OR.sent(request) }
    OR.sent(request, OR::W::OllamaConfig.new.completion("qwen3")).as_h.has_key?("cache").should be_false
  end

  it "sends raw Compatibility knobs unchanged but refuses ignored native options" do
    wire = OR::W::OllamaConfig.new.completion("qwen3")
    [JSON.parse(%({"keep_alive":"10m"})), JSON.parse(%({"think":true}))].each do |params|
      request = OC::Request::CompletionRequest.new(chat_history: [OC::Message.user("hi")], additional_params: params)
      body = OR.sent(request, wire)
      params.as_h.each { |key, value| body[key].should eq(value) }
      body.as_h.has_key?("reasoning_effort").should be_false
    end
    [JSON.parse(%({"num_ctx":8192})), JSON.parse(%({"options":{"num_ctx":8192}}))].each do |params|
      request = OC::Request::CompletionRequest.new(chat_history: [OC::Message.user("hi")], additional_params: params)
      expect_raises(Crig::EncodeError, /OpenAI-compatible API ignores/) { OR.sent(request, wire) }
    end
  end
end
