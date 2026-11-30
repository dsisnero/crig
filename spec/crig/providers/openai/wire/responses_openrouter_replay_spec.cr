require "../../../../spec_helper"

private alias ORRC = Crig::Completion
private alias ORRW = Crig::Providers::OpenAI::Wire

private def openrouter_responses_config
  Crig::Providers::OpenAI::OpenAIConfig.with_key(ORRW::Dialects::OPENROUTER, "router-key")
end

private def openrouter_responses_target
  openrouter_responses_config.responses("openai/gpt-5.4").describe.replay || raise "missing OpenRouter Responses replay target"
end

private def openrouter_responses_turn(blocks : Array(ORRC::AssistantContent), provider : String = "openrouter", model : String = "openai/gpt-5.4", stop : ORRC::StopReason = ORRC::StopReason.stop)
  ORRC::Message.assistant(ORRC::AssistantMessage.new(blocks, ORRC::Origin.new("openai.responses", provider, model), stop))
end

private def openrouter_responses_body(request : ORRC::Request::CompletionRequest, wire = openrouter_responses_config.responses("openai/gpt-5.4"))
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  wire.responses_request(prepared, false)
end

private def capture_openrouter_responses_driver(wire)
  [false, true].each do |streaming|
    reply = %({"id":"resp_xai","object":"response","created_at":0,"status":"completed","model":"reported","output":[{"type":"message","id":"msg_reply","status":"completed","role":"assistant","content":[{"type":"output_text","text":"done","annotations":[]}]}]})
    frame = streaming ? %({"type":"response.completed","sequence_number":1,"response":#{reply}}) : reply
    transport = WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(frame)])
    driver = Crig::Driver::Model.new(wire, transport)
    item = JSON.parse(%({"type":"message","id":"msg_native","phase":"commentary","role":"assistant","content":[{"type":"output_text","text":"answer","annotations":[]}],"vendor":"kept"}))
    request = ORRC::Request::CompletionRequest.new(chat_history: [ORRC::Message.user("q"), openrouter_responses_turn([ORRC::AssistantContent.text("answer").with_native(item)], model: "effective")], preamble: "rules", model: "effective")
    reply = streaming ? driver.stream(request).finish : driver.call(request)
    encoded = transport.payloads.first
    body = JSON.parse(String.new(encoded.body.bytes || raise "body"))
    encoded.request.resource.should eq("/api/v1/responses")
    encoded.request.headers["Authorization"].should eq("Bearer router-key")
    body["input"][0]["role"].as_s.should eq("system")
    body["input"][0]["content"][0]["text"].as_s.should eq("rules")
    body["input"][2].should eq(item)
    body.as_h.has_key?("instructions").should be_false
    body["model"].as_s.should eq("effective")
    body["stream"]?.should eq(streaming ? JSON::Any.new(true) : nil)
    reply.origin.api.as_str.should eq("openai.responses")
    reply.origin.provider.should eq("openrouter")
    reply.origin.model.should eq("effective")
    reply.origin.response_model.should eq("reported")
  end
end

describe "OpenRouter Responses native replay" do
  it "adopts direct and explicitly routed Responses descriptors while the default remains Chat" do
    config = openrouter_responses_config
    config.completion("openai/gpt-5.4").route.chat?.should be_true
    [config.responses("openai/gpt-5.4").describe, config.with_route(ORRW::Route::Responses).completion("openai/gpt-5.4").describe].each do |descriptor|
      target = descriptor.replay || raise "missing OpenRouter Responses replay target"
      target.api.as_str.should eq("openai.responses")
      target.provider.should eq("openrouter")
      target.model.should eq("openai/gpt-5.4")
      target.call_id_slot.should eq("/call_id")
      target.binds_context?("openai/gpt-5.4").should be_false
      descriptor.capabilities.completion.composes_native_output_with_tools?.should be_true
    end
  end

  it "uses the OpenAI Responses vision rule after the vendor prefix" do
    target = openrouter_responses_target
    %w[openai/gpt-3.5-custom unknown/gpt-4-0125-preview-custom].each do |model|
      target.accepts(model).user_images?.should be_false
      target.accepts(model).tool_result_images?.should be_false
    end
    %w[openai/gpt-4o deepseek/deepseek-custom].each do |model|
      target.accepts(model).user_images?.should be_true
      target.accepts(model).tool_result_images?.should be_true
      target.accepts(model).assistant_images?.should be_false
    end
    chat = openrouter_responses_config.chat("deepseek/deepseek-custom").describe.replay || raise "Chat target"
    chat.accepts("deepseek/deepseek-custom").user_images?.should be_false
  end

  it "refuses gateway image and document file IDs but carries URLs" do
    target = openrouter_responses_target
    image = ORRC::Image.new(ORRC::DocumentSourceKind.file_id("file-image"))
    [ORRC::History::Place::User, ORRC::History::Place::ToolResult].each do |place|
      target.encodes("openai/gpt-5.4", ORRC::History::Media.new(image, place)).should be_false
    end
    document = ORRC::Document.new(ORRC::DocumentSourceKind.file_id("file-document"))
    target.encodes("openai/gpt-5.4", ORRC::History::Media.new(document)).should be_false
    url = ORRC::Document.new(ORRC::DocumentSourceKind.url("https://example.invalid/a.pdf"))
    target.encodes("openai/gpt-5.4", ORRC::History::Media.new(url)).should be_true
  end

  it "replays own native items, rebuilds foreign items and omits failed turns" do
    item = JSON.parse(%({"type":"message","id":"msg_own","phase":"commentary","vendor":"keep"}))
    text = ORRC::AssistantContent.text("answer").with_native(item)
    request = ORRC::Request::CompletionRequest.new(chat_history: [ORRC::Message.user("q"), openrouter_responses_turn([text]), openrouter_responses_turn([text], provider: "other"), openrouter_responses_turn([ORRC::AssistantContent.text("failed")], stop: ORRC::StopReason.error("failed"))])
    input = openrouter_responses_body(request)["input"].as_a
    input.size.should eq(3)
    input[1].should eq(item)
    input[2].should eq(JSON.parse(%({"type":"message","role":"assistant","id":"msg_rig_2","status":"completed","content":[{"type":"output_text","text":"answer","annotations":[]}]})))
  end

  it "rebuilds edited text under its message id and phase" do
    original = ORRC::AssistantContent.text("answer").with_native(JSON.parse(%({"type":"message","id":"msg_own","phase":"commentary","vendor":"drop"}))).text || raise "text"
    edited = ORRC::Text.new("edited")
    edited.native = original.native
    block = ORRC::AssistantContent.new(ORRC::AssistantContent::Kind::Text, text: edited)
    input = openrouter_responses_body(ORRC::Request::CompletionRequest.new(chat_history: [ORRC::Message.user("q"), openrouter_responses_turn([block])]))["input"]
    input[1].should eq(JSON.parse(%({"type":"message","role":"assistant","id":"msg_own","phase":"commentary","status":"completed","content":[{"type":"output_text","text":"edited","annotations":[]}]})))
  end

  it "drops unresolved stateless reasoning and rebuilds the following item without its id" do
    reasoning = ORRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"type":"reasoning","id":"rs_1","summary":[]})))
    text = ORRC::AssistantContent.text("answer").with_native(JSON.parse(%({"type":"message","id":"msg_1"})))
    history = [ORRC::Message.user("q"), openrouter_responses_turn([reasoning, text])]
    stored = openrouter_responses_body(ORRC::Request::CompletionRequest.new(chat_history: history))
    stored["input"][1]["id"].as_s.should eq("rs_1")
    stateless = openrouter_responses_body(ORRC::Request::CompletionRequest.new(chat_history: history, additional_params: JSON.parse(%({"store":false}))))
    stateless["input"].as_a.size.should eq(2)
    stateless["input"][1]["id"].as_s.should eq("msg_rig_1")
    cipher = reasoning.with_native(JSON.parse(%({"type":"reasoning","id":"rs_1","encrypted_content":"cipher","summary":[]})))
    input = openrouter_responses_body(ORRC::Request::CompletionRequest.new(chat_history: [ORRC::Message.user("q"), openrouter_responses_turn([cipher, text])], additional_params: JSON.parse(%({"store":false}))))["input"]
    input[1]["encrypted_content"].as_s.should eq("cipher")
    input[2]["id"].as_s.should eq("msg_1")
  end

  it "pairs normalized foreign custom calls and their outputs" do
    block = ORRC::AssistantContent.tool_call("bad id|item!", "lookup", JSON.parse(%({"input":"raw code"})))
    call = block.tool_call || raise "call"
    result = ORRC::UserContent.new(ORRC::UserContent::Kind::ToolResult, tool_result: call.result([ORRC::ToolResultContent.text("ok")]))
    request = ORRC::Request::CompletionRequest.new(chat_history: [ORRC::Message.user("q"), openrouter_responses_turn([block], provider: "other"), ORRC::Message.user([result])], additional_params: JSON.parse(%({"tools":[{"type":"custom","name":"lookup"}]})))
    input = openrouter_responses_body(request)["input"]
    input[1].should eq(JSON.parse(%({"type":"custom_tool_call","call_id":"bad_id_item","name":"lookup","input":"raw code"})))
    input[2].should eq(JSON.parse(%({"type":"custom_tool_call_output","call_id":"bad_id_item","output":"ok"})))
  end

  it "keeps leading tool results for stored continuation and reads the OpenRouter typed options" do
    %w[previous_response_id conversation].each do |key|
      request = ORRC::Request::CompletionRequest.new(chat_history: [ORRC::Message.user([ORRC::UserContent.tool_result("call_1", "done")])], additional_params: JSON.parse({key => "stored"}.to_json)).provider_option(Crig::Providers::OpenRouter::OpenRouterOptions.new.session_id("session"))
      body = openrouter_responses_body(request)
      body["input"][0]["type"].as_s.should eq("function_call_output")
      body["input"][0]["call_id"].as_s.should eq("call_1")
      body["session_id"].as_s.should eq("session")
    end
    openrouter_responses_target.continues_stored?(ORRC::Request::CompletionRequest.new(chat_history: [ORRC::Message.user("q")], additional_params: JSON.parse(%({"conversation":null})))).should be_false
  end

  it "downgrades gateway file IDs and carries vision URLs" do
    image = ORRC::UserContent.new(ORRC::UserContent::Kind::Image, image: ORRC::Image.new(ORRC::DocumentSourceKind.file_id("file-image")))
    document = ORRC::UserContent.new(ORRC::UserContent::Kind::Document, document: ORRC::Document.new(ORRC::DocumentSourceKind.file_id("file-document")))
    request = ORRC::Request::CompletionRequest.new(chat_history: [ORRC::Message.user([image, document, ORRC::UserContent.image_url("https://example.invalid/image.png")])])
    input = openrouter_responses_body(request)["input"]
    input[0]["content"][0]["text"].as_s.should eq(ORRC::History::IMAGE_UNSENDABLE)
    input[1]["content"][0]["text"].as_s.should eq(ORRC::History::DOCUMENT_UNSENDABLE)
    input[2]["content"][0]["image_url"].as_s.should eq("https://example.invalid/image.png")
    request = ORRC::Request::CompletionRequest.new(chat_history: [ORRC::Message.user([ORRC::UserContent.image_url("https://example.invalid/image.png")])], model: "unknown/gpt-3.5-custom")
    openrouter_responses_body(request)["input"][0]["content"][0]["text"].as_s.should eq(ORRC::History::USER_IMAGE_OMITTED)
  end

  it "uses wire-owned tools and carries URL images inside native function outputs" do
    wire = openrouter_responses_config.responses("openai/gpt-5.4").with_tool(Crig::Providers::OpenAI::ResponsesToolDefinition.function("lookup", "lookup", JSON.parse(%({"type":"object"}))))
    block = ORRC::AssistantContent.tool_call("call_1", "lookup", JSON.parse("{}")).with_native(JSON.parse(%({"type":"function_call","id":"fc_1","call_id":"old","name":"lookup","arguments":"{}"})))
    call = block.tool_call || raise "call"
    image = ORRC::Image.new(ORRC::DocumentSourceKind.url("https://example.invalid/result.png"))
    result = call.result([ORRC::ToolResultContent.text("before"), ORRC::ToolResultContent.new(ORRC::ToolResultContent::Kind::Image, image: image)])
    user = ORRC::UserContent.new(ORRC::UserContent::Kind::ToolResult, tool_result: result)
    body = openrouter_responses_body(ORRC::Request::CompletionRequest.new(chat_history: [ORRC::Message.user("q"), openrouter_responses_turn([block]), ORRC::Message.user([user])]), wire)
    body["input"][1]["id"].as_s.should eq("fc_1")
    body["input"][1]["call_id"].as_s.should eq("call_1")
    body["input"][2].should eq(JSON.parse(%({"type":"function_call_output","call_id":"call_1","status":"completed","output":[{"type":"input_text","text":"before"},{"type":"input_image","image_url":"https://example.invalid/result.png","detail":"auto"}]})))
    body["tools"][0]["name"].as_s.should eq("lookup")
  end

  it "merges typed routing preferences into the actual body below raw fields" do
    options = Crig::Providers::OpenRouter::OpenRouterOptions.new.provider(Crig::Providers::OpenRouter::ProviderPreferences.new.only(["openai"]).allow_fallbacks(false)).top_k(5)
    request = ORRC::Request::CompletionRequest.new(chat_history: [ORRC::Message.user("q")], additional_params: JSON.parse(%({"provider":{"only":["anthropic"]},"top_k":9}))).provider_option(options)
    body = openrouter_responses_body(request)
    body["provider"].should eq(JSON.parse(%({"only":["anthropic"],"allow_fallbacks":false})))
    body["top_k"].as_i.should eq(9)
    request.additional_params.should eq(JSON.parse(%({"provider":{"only":["anthropic"]},"top_k":9})))
  end

  it "keeps raw input and model precedence while unioning ciphertext include" do
    request = ORRC::Request::CompletionRequest.new(chat_history: [ORRC::Message.user("q")], additional_params: JSON.parse(%({"input":[{"type":"future","raw":true}],"model":"raw","store":false,"include":["existing"],"stream":true})))
    body = openrouter_responses_body(request)
    body["input"].should eq(JSON.parse(%([{"type":"future","raw":true}])))
    body["model"].as_s.should eq("raw")
    body["include"].should eq(JSON.parse(%(["existing","reasoning.encrypted_content"])))
    body.as_h.has_key?("stream").should be_false
  end

  it "captures native input on actual direct and routed unary and streaming drivers" do
    capture_openrouter_responses_driver(openrouter_responses_config.responses("handle"))
    capture_openrouter_responses_driver(openrouter_responses_config.with_route(ORRW::Route::Responses).completion("handle"))
  end
  it "keeps all system messages in input and documents after leading instructions" do
    request = ORRC::Request::CompletionRequest.new([ORRC::Message.system("first"), ORRC::Message.assistant("answer"), ORRC::Message.system("later"), ORRC::Message.user("next")], documents: [ORRC::Request::Document.new("doc_1", "document body")])
    body = openrouter_responses_body(request)
    body["instructions"]?.should be_nil
    input = body["input"].as_a
    input.map { |item| item["role"].as_s }.should eq(%w[system user assistant system user])
    input[1].to_json.should contain("<file id: doc_1>")
    input.count { |item| item.to_json.includes?("<file id: doc_1>") }.should eq(1)
    input[3]["content"][0]["text"].as_s.should eq("later")
  end

  it "sanitizes strict function tools from request, raw and wire sources in order" do
    schema = JSON.parse(%({"type":"object","properties":{"q":{"type":"string"}}}))
    wire = openrouter_responses_config.responses("openai/gpt-5.4").with_strict_tools.with_tool(Crig::Providers::OpenAI::ResponsesToolDefinition.function("wire", "wire", schema))
    request = ORRC::Request::CompletionRequest.new(chat_history: [ORRC::Message.user("q")], tools: [ORRC::ToolDefinition.new("request", "request", schema)], additional_params: JSON.parse(%({"tools":[{"type":"function","name":"raw","parameters":#{schema.to_json}},{"type":"web_search"}]})))
    body = openrouter_responses_body(request, wire)
    tools = body["tools"].as_a
    tools.size.should eq(4)
    tools.select { |tool| tool["type"].as_s == "function" }.map { |tool| tool["name"].as_s }.should eq(%w[request raw wire])
    tools.select { |tool| tool["type"].as_s == "function" }.each do |tool|
      tool["strict"].as_bool.should be_true
      tool["parameters"]["additionalProperties"].as_bool.should be_false
      tool["parameters"]["required"].should eq(JSON.parse(%(["q"])))
    end
    tools[2].should eq(JSON.parse(%({"type":"web_search"})))
    request.tools[0].parameters.should eq(schema)
  end

  it "keeps native identity across prompt changes and rebuilds on a requested model override" do
    item = JSON.parse(%({"type":"message","id":"msg_own","vendor":"kept"}))
    origin = ORRC::Origin.new("openai.responses", "openrouter", "openai/gpt-5.4")
    origin.context = ORRC::Fingerprint.of(JSON.parse(%({"old":"context"})))
    turn = ORRC::Message.assistant(ORRC::AssistantMessage.new([ORRC::AssistantContent.text("answer").with_native(item)], origin, ORRC::StopReason.stop))
    request = ORRC::Request::CompletionRequest.new(chat_history: [ORRC::Message.user("q"), turn], preamble: "new instructions")
    openrouter_responses_body(request)["input"][2].should eq(item)
    request = ORRC::Request::CompletionRequest.new(chat_history: [ORRC::Message.user("q"), turn], model: "other/model")
    body = openrouter_responses_body(request)
    body["model"].as_s.should eq("other/model")
    body["input"][1]["id"].as_s.should eq("msg_rig_1")
    body["input"][1]["content"][0]["text"].as_s.should eq("answer")
  end
end
