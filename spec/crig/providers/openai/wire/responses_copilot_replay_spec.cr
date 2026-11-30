require "../../../../spec_helper"

private alias CPRC = Crig::Completion
private alias CPRW = Crig::Providers::OpenAI::Wire

private def copilot_responses_config
  Crig::Providers::OpenAI::OpenAIConfig.with_key(CPRW::Dialects::COPILOT, "session-token")
end

private def copilot_responses_target
  copilot_responses_config.responses("gpt-5.3-codex").describe.replay || raise "missing Copilot Responses target"
end

private def copilot_responses_turn(blocks : Array(CPRC::AssistantContent), provider : String = "copilot", model : String = "gpt-5.3-codex", stop : CPRC::StopReason = CPRC::StopReason.stop)
  CPRC::Message.assistant(CPRC::AssistantMessage.new(blocks, CPRC::Origin.new("openai.responses", provider, model), stop))
end

private def copilot_responses_body(request : CPRC::Request::CompletionRequest, wire = copilot_responses_config.responses("gpt-5.3-codex"))
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  wire.responses_request(prepared, false)
end

private def capture_copilot_responses_driver(wire)
  [false, true].each do |streaming|
    reply = %({"id":"resp_xai","object":"response","created_at":0,"status":"completed","model":"reported","output":[{"type":"message","id":"msg_reply","status":"completed","role":"assistant","content":[{"type":"output_text","text":"done","annotations":[]}]}]})
    frame = streaming ? %({"type":"response.completed","sequence_number":1,"response":#{reply}}) : reply
    transport = WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(frame)])
    driver = Crig::Driver::Model.new(wire, transport)
    item = JSON.parse(%({"type":"message","id":"msg_native","phase":"commentary","role":"assistant","content":[{"type":"output_text","text":"answer","annotations":[]}],"vendor":"kept"}))
    request = CPRC::Request::CompletionRequest.new(chat_history: [CPRC::Message.user("q"), copilot_responses_turn([CPRC::AssistantContent.text("answer").with_native(item)], model: "effective")], preamble: "rules", model: "effective")
    reply = streaming ? driver.stream(request).finish : driver.call(request)
    encoded = transport.payloads.first
    body = JSON.parse(String.new(encoded.body.bytes || raise "body"))
    encoded.request.resource.should eq("/responses")
    encoded.request.headers["Authorization"].should eq("Bearer session-token")
    encoded.request.headers["openai-intent"].should eq("conversation-panel")
    encoded.request.headers["X-Initiator"].should eq("agent")
    encoded.request.headers["editor-version"].should eq(Crig::Providers::Copilot::EDITOR_VERSION)
    encoded.request.headers["x-request-id"].should_not be_empty
    body["input"][0]["role"].as_s.should eq("system")
    body["input"][0]["content"][0]["text"].as_s.should eq("rules")
    body["input"][2].should eq(item)
    body.as_h.has_key?("instructions").should be_false
    body["model"].as_s.should eq("effective")
    body["stream"]?.should eq(streaming ? JSON::Any.new(true) : nil)
    reply.origin.api.as_str.should eq("openai.responses")
    reply.origin.provider.should eq("copilot")
    reply.origin.model.should eq("effective")
    reply.origin.response_model.should eq("reported")
  end
end

describe "Copilot Responses native replay" do
  it "adopts direct and Codex-routed Responses while other models use Chat" do
    config = copilot_responses_config
    config.completion("gpt-4o").route.chat?.should be_true
    [config.responses("gpt-5.3-codex").describe, config.completion("FUTURE-CODEX-model").describe].each do |descriptor|
      target = descriptor.replay || raise "missing Copilot Responses target"
      target.api.as_str.should eq("openai.responses")
      target.provider.should eq("copilot")
      target.model.should eq(descriptor.model)
      target.call_id_slot.should eq("/call_id")
      target.binds_context?(target.model).should be_false
    end
  end

  it "refuses file IDs on both Chat and Responses because Copilot keeps no files" do
    image = CPRC::Image.new(CPRC::DocumentSourceKind.file_id("file-image"))
    document = CPRC::Document.new(CPRC::DocumentSourceKind.file_id("file-document"))
    [copilot_responses_config.chat("gpt-4o").describe, copilot_responses_config.responses("gpt-5.3-codex").describe].each do |descriptor|
      target = descriptor.replay || raise "missing target"
      [CPRC::History::Place::User, CPRC::History::Place::ToolResult].each do |place|
        target.encodes(target.model, CPRC::History::Media.new(image, place)).should be_false
      end
      target.encodes(target.model, CPRC::History::Media.new(document)).should be_false
    end
  end
  it "replays own native items, rebuilds foreign items and omits failed turns" do
    item = JSON.parse(%({"type":"message","id":"msg_own","phase":"commentary","vendor":"keep"}))
    text = CPRC::AssistantContent.text("answer").with_native(item)
    request = CPRC::Request::CompletionRequest.new(chat_history: [CPRC::Message.user("q"), copilot_responses_turn([text]), copilot_responses_turn([text], provider: "other"), copilot_responses_turn([CPRC::AssistantContent.text("failed")], stop: CPRC::StopReason.error("failed"))])
    input = copilot_responses_body(request)["input"].as_a
    input.size.should eq(3)
    input[1].should eq(item)
    input[2].should eq(JSON.parse(%({"type":"message","role":"assistant","id":"msg_rig_2","status":"completed","content":[{"type":"output_text","text":"answer","annotations":[]}]})))
  end

  it "rebuilds edited text under its message id and phase" do
    original = CPRC::AssistantContent.text("answer").with_native(JSON.parse(%({"type":"message","id":"msg_own","phase":"commentary","vendor":"drop"}))).text || raise "text"
    edited = CPRC::Text.new("edited")
    edited.native = original.native
    block = CPRC::AssistantContent.new(CPRC::AssistantContent::Kind::Text, text: edited)
    input = copilot_responses_body(CPRC::Request::CompletionRequest.new(chat_history: [CPRC::Message.user("q"), copilot_responses_turn([block])]))["input"]
    input[1].should eq(JSON.parse(%({"type":"message","role":"assistant","id":"msg_own","phase":"commentary","status":"completed","content":[{"type":"output_text","text":"edited","annotations":[]}]})))
  end

  it "drops unresolved stateless reasoning and rebuilds the following item without its id" do
    reasoning = CPRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"type":"reasoning","id":"rs_1","summary":[]})))
    text = CPRC::AssistantContent.text("answer").with_native(JSON.parse(%({"type":"message","id":"msg_1"})))
    history = [CPRC::Message.user("q"), copilot_responses_turn([reasoning, text])]
    stored = copilot_responses_body(CPRC::Request::CompletionRequest.new(chat_history: history))
    stored["input"][1]["id"].as_s.should eq("rs_1")
    stateless = copilot_responses_body(CPRC::Request::CompletionRequest.new(chat_history: history, additional_params: JSON.parse(%({"store":false}))))
    stateless["input"].as_a.size.should eq(2)
    stateless["input"][1]["id"].as_s.should eq("msg_rig_1")
    cipher = reasoning.with_native(JSON.parse(%({"type":"reasoning","id":"rs_1","encrypted_content":"cipher","summary":[]})))
    input = copilot_responses_body(CPRC::Request::CompletionRequest.new(chat_history: [CPRC::Message.user("q"), copilot_responses_turn([cipher, text])], additional_params: JSON.parse(%({"store":false}))))["input"]
    input[1]["encrypted_content"].as_s.should eq("cipher")
    input[2]["id"].as_s.should eq("msg_1")
  end

  it "pairs normalized foreign custom calls and their outputs" do
    block = CPRC::AssistantContent.tool_call("bad id|item!", "lookup", JSON.parse(%({"input":"raw code"})))
    call = block.tool_call || raise "call"
    result = CPRC::UserContent.new(CPRC::UserContent::Kind::ToolResult, tool_result: call.result([CPRC::ToolResultContent.text("ok")]))
    request = CPRC::Request::CompletionRequest.new(chat_history: [CPRC::Message.user("q"), copilot_responses_turn([block], provider: "other"), CPRC::Message.user([result])], additional_params: JSON.parse(%({"tools":[{"type":"custom","name":"lookup"}]})))
    input = copilot_responses_body(request)["input"]
    input[1].should eq(JSON.parse(%({"type":"custom_tool_call","call_id":"bad_id_item","name":"lookup","input":"raw code"})))
    input[2].should eq(JSON.parse(%({"type":"custom_tool_call_output","call_id":"bad_id_item","output":"ok"})))
  end

  it "keeps leading tool results for stored continuation and reads the empty Copilot provider options" do
    %w[previous_response_id conversation].each do |key|
      request = CPRC::Request::CompletionRequest.new(chat_history: [CPRC::Message.user([CPRC::UserContent.tool_result("call_1", "done")])], additional_params: JSON.parse({key => "stored"}.to_json)).provider_option(Crig::Providers::Copilot::CopilotOptions.new)
      body = copilot_responses_body(request)
      body["input"][0]["type"].as_s.should eq("function_call_output")
      body["input"][0]["call_id"].as_s.should eq("call_1")
      body["session_id"]?.should be_nil
    end
    copilot_responses_target.continues_stored?(CPRC::Request::CompletionRequest.new(chat_history: [CPRC::Message.user("q")], additional_params: JSON.parse(%({"conversation":null})))).should be_false
  end

  it "downgrades gateway file IDs and carries vision URLs" do
    image = CPRC::UserContent.new(CPRC::UserContent::Kind::Image, image: CPRC::Image.new(CPRC::DocumentSourceKind.file_id("file-image")))
    document = CPRC::UserContent.new(CPRC::UserContent::Kind::Document, document: CPRC::Document.new(CPRC::DocumentSourceKind.file_id("file-document")))
    request = CPRC::Request::CompletionRequest.new(chat_history: [CPRC::Message.user([image, document, CPRC::UserContent.image_url("https://example.invalid/image.png")])])
    input = copilot_responses_body(request)["input"]
    input[0]["content"][0]["text"].as_s.should eq(CPRC::History::IMAGE_UNSENDABLE)
    input[1]["content"][0]["text"].as_s.should eq(CPRC::History::DOCUMENT_UNSENDABLE)
    input[2]["content"][0]["image_url"].as_s.should eq("https://example.invalid/image.png")
    request = CPRC::Request::CompletionRequest.new(chat_history: [CPRC::Message.user([CPRC::UserContent.image_url("https://example.invalid/image.png")])], model: "unknown/gpt-3.5-custom")
    copilot_responses_body(request)["input"][0]["content"][0]["text"].as_s.should eq(CPRC::History::USER_IMAGE_OMITTED)
  end

  it "uses wire-owned tools and carries URL images inside native function outputs" do
    wire = copilot_responses_config.responses("gpt-5.3-codex").with_tool(Crig::Providers::OpenAI::ResponsesToolDefinition.function("lookup", "lookup", JSON.parse(%({"type":"object"}))))
    block = CPRC::AssistantContent.tool_call("call_1", "lookup", JSON.parse("{}")).with_native(JSON.parse(%({"type":"function_call","id":"fc_1","call_id":"old","name":"lookup","arguments":"{}"})))
    call = block.tool_call || raise "call"
    image = CPRC::Image.new(CPRC::DocumentSourceKind.url("https://example.invalid/result.png"))
    result = call.result([CPRC::ToolResultContent.text("before"), CPRC::ToolResultContent.new(CPRC::ToolResultContent::Kind::Image, image: image)])
    user = CPRC::UserContent.new(CPRC::UserContent::Kind::ToolResult, tool_result: result)
    body = copilot_responses_body(CPRC::Request::CompletionRequest.new(chat_history: [CPRC::Message.user("q"), copilot_responses_turn([block]), CPRC::Message.user([user])]), wire)
    body["input"][1]["id"].as_s.should eq("fc_1")
    body["input"][1]["call_id"].as_s.should eq("call_1")
    body["input"][2].should eq(JSON.parse(%({"type":"function_call_output","call_id":"call_1","status":"completed","output":[{"type":"input_text","text":"before"},{"type":"input_image","image_url":"https://example.invalid/result.png","detail":"auto"}]})))
    body["tools"][0]["name"].as_s.should eq("lookup")
  end

  it "keeps raw input and model precedence while unioning ciphertext include" do
    request = CPRC::Request::CompletionRequest.new(chat_history: [CPRC::Message.user("q")], additional_params: JSON.parse(%({"input":[{"type":"future","raw":true}],"model":"raw","store":false,"include":["existing"],"stream":true})))
    body = copilot_responses_body(request)
    body["input"].should eq(JSON.parse(%([{"type":"future","raw":true}])))
    body["model"].as_s.should eq("raw")
    body["include"].should eq(JSON.parse(%(["existing","reasoning.encrypted_content"])))
    body.as_h.has_key?("stream").should be_false
  end

  it "captures native input on actual direct and routed unary and streaming drivers" do
    capture_copilot_responses_driver(copilot_responses_config.responses("handle"))
    capture_copilot_responses_driver(copilot_responses_config.completion("handle-codex"))
  end
  it "keeps all system messages in input and documents after leading instructions" do
    request = CPRC::Request::CompletionRequest.new([CPRC::Message.system("first"), CPRC::Message.assistant("answer"), CPRC::Message.system("later"), CPRC::Message.user("next")], documents: [CPRC::Request::Document.new("doc_1", "document body")])
    body = copilot_responses_body(request)
    body["instructions"]?.should be_nil
    input = body["input"].as_a
    input.map { |item| item["role"].as_s }.should eq(%w[system user assistant system user])
    input[1].to_json.should contain("<file id: doc_1>")
    input.count { |item| item.to_json.includes?("<file id: doc_1>") }.should eq(1)
    input[3]["content"][0]["text"].as_s.should eq("later")
  end

  it "sanitizes function tools from all sources by default" do
    schema = JSON.parse(%({"type":"object","properties":{"q":{"type":"string"}}}))
    wire = copilot_responses_config.responses("gpt-5.3-codex").with_tool(Crig::Providers::OpenAI::ResponsesToolDefinition.function("wire", "wire", schema))
    request = CPRC::Request::CompletionRequest.new(chat_history: [CPRC::Message.user("q")], tools: [CPRC::ToolDefinition.new("request", "request", schema)], additional_params: JSON.parse(%({"tools":[{"type":"function","name":"raw","parameters":#{schema.to_json}},{"type":"web_search"}]})))
    body = copilot_responses_body(request, wire)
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
    origin = CPRC::Origin.new("openai.responses", "copilot", "gpt-5.3-codex")
    origin.context = CPRC::Fingerprint.of(JSON.parse(%({"old":"context"})))
    turn = CPRC::Message.assistant(CPRC::AssistantMessage.new([CPRC::AssistantContent.text("answer").with_native(item)], origin, CPRC::StopReason.stop))
    request = CPRC::Request::CompletionRequest.new(chat_history: [CPRC::Message.user("q"), turn], preamble: "new instructions")
    copilot_responses_body(request)["input"][2].should eq(item)
    request = CPRC::Request::CompletionRequest.new(chat_history: [CPRC::Message.user("q"), turn], model: "other/model")
    body = copilot_responses_body(request)
    body["model"].as_s.should eq("other/model")
    body["input"][1]["id"].as_s.should eq("msg_rig_1")
    body["input"][1]["content"][0]["text"].as_s.should eq("answer")
  end
end
