require "../../../../spec_helper"

private alias AZRC = Crig::Completion
private alias AZRW = Crig::Providers::OpenAI::Wire

private def azure_responses_config(bearer : Bool = false)
  config = Crig::Providers::OpenAI::OpenAIConfig.with_key(AZRW::Dialects::AZURE, "azure-key")
    .with_base_url("https://example.openai.azure.com/openai/v1/")
    .with_api_version("configured-version")
  bearer ? config.with_auth(AZRW::Auth::Bearer) : config
end

private def azure_responses_target
  azure_responses_config.responses("deployment-a").describe.replay || raise "missing Azure Responses target"
end

private def azure_responses_turn(blocks : Array(AZRC::AssistantContent), provider : String = "azure.openai", model : String = "deployment-a", stop : AZRC::StopReason = AZRC::StopReason.stop)
  AZRC::Message.assistant(AZRC::AssistantMessage.new(blocks, AZRC::Origin.new("openai.responses", provider, model), stop))
end

private def azure_responses_body(request : AZRC::Request::CompletionRequest, wire = azure_responses_config.responses("deployment-a"))
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  wire.responses_request(prepared, false)
end

private def capture_azure_responses_driver(wire, bearer : Bool)
  [false, true].each do |streaming|
    reply = %({"id":"resp_azure","object":"response","created_at":0,"status":"completed","model":"reported","output":[{"type":"message","id":"msg_reply","status":"completed","role":"assistant","content":[{"type":"output_text","text":"done","annotations":[]}]}]})
    frame = streaming ? %({"type":"response.completed","sequence_number":1,"response":#{reply}}) : reply
    transport = WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(frame)])
    driver = Crig::Driver::Model.new(wire, transport)
    item = JSON.parse(%({"type":"message","id":"msg_native","phase":"commentary","role":"assistant","content":[{"type":"output_text","text":"answer","annotations":[]}],"vendor":"kept"}))
    request = AZRC::Request::CompletionRequest.new(chat_history: [AZRC::Message.user("q"), azure_responses_turn([AZRC::AssistantContent.text("answer").with_native(item)], model: "effective")], preamble: "rules", model: "effective")
    reply = streaming ? driver.stream(request).finish : driver.call(request)
    encoded = transport.payloads.first
    body = JSON.parse(String.new(encoded.body.bytes || raise "body"))
    encoded.request.resource.should eq("/openai/v1/responses")
    encoded.request.headers["api-key"]?.should eq(bearer ? nil : "azure-key")
    encoded.request.headers["Authorization"]?.should eq(bearer ? "Bearer azure-key" : nil)
    body["instructions"].as_s.should eq("rules")
    body["input"][1].should eq(item)
    body["model"].as_s.should eq("effective")
    body["stream"]?.should eq(streaming ? JSON::Any.new(true) : nil)
    reply.origin.api.as_str.should eq("openai.responses")
    reply.origin.provider.should eq("azure.openai")
    reply.origin.model.should eq("effective")
    reply.origin.response_model.should eq("reported")
  end
end

describe "Azure Responses native replay" do
  it "adopts direct and explicitly routed Responses while the default stays Chat" do
    config = azure_responses_config
    config.completion("deployment-a").route.chat?.should be_true
    [config.responses("deployment-a").describe, config.with_route(AZRW::Route::Responses).completion("deployment-a").describe].each do |descriptor|
      target = descriptor.replay || raise "missing Azure Responses target"
      target.api.as_str.should eq("openai.responses")
      target.provider.should eq("azure.openai")
      target.model.should eq("deployment-a")
      target.call_id_slot.should eq("/call_id")
      target.binds_context?("deployment-a").should be_false
      descriptor.capabilities.completion.composes_native_output_with_tools?.should be_true
    end
  end

  it "preserves the base path without Chat deployment routing and uses the configured auth" do
    [false, true].each do |bearer|
      config = azure_responses_config(bearer)
      wire = config.responses("deployment-a")
      request = AZRC::Request::CompletionRequest.new(chat_history: [AZRC::Message.user("q")], model: "other-model")
      encoded = wire.encode(request, Crig::Wire::Mode::Unary)
      encoded.request.resource.should eq("/openai/v1/responses")
      body = JSON.parse(String.new(encoded.body.bytes || raise "body"))
      body["model"].as_s.should eq("other-model")
      encoded.request.headers["api-key"]?.should eq(bearer ? nil : "azure-key")
      encoded.request.headers["Authorization"]?.should eq(bearer ? "Bearer azure-key" : nil)
      bare = config.with_base_url("https://example.openai.azure.com").responses("deployment-a").encode(request, Crig::Wire::Mode::Unary)
      bare.request.resource.should eq("/responses")
    end
  end

  it "carries OpenAI-contract file IDs on user and tool-result input but no assistant images" do
    target = azure_responses_target
    image = AZRC::Image.new(AZRC::DocumentSourceKind.file_id("file-image"))
    [AZRC::History::Place::User, AZRC::History::Place::ToolResult].each do |place|
      target.encodes("deployment-a", AZRC::History::Media.new(image, place)).should be_true
    end
    target.encodes("deployment-a", AZRC::History::Media.new(image, AZRC::History::Place::Assistant)).should be_false
    document = AZRC::Document.new(AZRC::DocumentSourceKind.file_id("file-document"))
    target.encodes("deployment-a", AZRC::History::Media.new(document)).should be_true
    target.accepts("vendor/gpt-3.5-custom").user_images?.should be_false
    target.accepts("vendor/gpt-4o").user_images?.should be_true
  end
  it "replays own native items, rebuilds foreign items and omits failed turns" do
    item = JSON.parse(%({"type":"message","id":"msg_own","phase":"commentary","vendor":"keep"}))
    text = AZRC::AssistantContent.text("answer").with_native(item)
    request = AZRC::Request::CompletionRequest.new(chat_history: [AZRC::Message.user("q"), azure_responses_turn([text]), azure_responses_turn([text], provider: "other"), azure_responses_turn([AZRC::AssistantContent.text("failed")], stop: AZRC::StopReason.error("failed"))])
    input = azure_responses_body(request)["input"].as_a
    input.size.should eq(3)
    input[1].should eq(item)
    input[2].should eq(JSON.parse(%({"type":"message","role":"assistant","id":"msg_rig_2","status":"completed","content":[{"type":"output_text","text":"answer","annotations":[]}]})))
  end

  it "rebuilds edited text under its message id and phase" do
    original = AZRC::AssistantContent.text("answer").with_native(JSON.parse(%({"type":"message","id":"msg_own","phase":"commentary","vendor":"drop"}))).text || raise "text"
    edited = AZRC::Text.new("edited")
    edited.native = original.native
    block = AZRC::AssistantContent.new(AZRC::AssistantContent::Kind::Text, text: edited)
    input = azure_responses_body(AZRC::Request::CompletionRequest.new(chat_history: [AZRC::Message.user("q"), azure_responses_turn([block])]))["input"]
    input[1].should eq(JSON.parse(%({"type":"message","role":"assistant","id":"msg_own","phase":"commentary","status":"completed","content":[{"type":"output_text","text":"edited","annotations":[]}]})))
  end

  it "drops unresolved stateless reasoning and rebuilds the following item without its id" do
    reasoning = AZRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"type":"reasoning","id":"rs_1","summary":[]})))
    text = AZRC::AssistantContent.text("answer").with_native(JSON.parse(%({"type":"message","id":"msg_1"})))
    history = [AZRC::Message.user("q"), azure_responses_turn([reasoning, text])]
    stored = azure_responses_body(AZRC::Request::CompletionRequest.new(chat_history: history))
    stored["input"][1]["id"].as_s.should eq("rs_1")
    stateless = azure_responses_body(AZRC::Request::CompletionRequest.new(chat_history: history, additional_params: JSON.parse(%({"store":false}))))
    stateless["input"].as_a.size.should eq(2)
    stateless["input"][1]["id"].as_s.should eq("msg_rig_1")
    cipher = reasoning.with_native(JSON.parse(%({"type":"reasoning","id":"rs_1","encrypted_content":"cipher","summary":[]})))
    input = azure_responses_body(AZRC::Request::CompletionRequest.new(chat_history: [AZRC::Message.user("q"), azure_responses_turn([cipher, text])], additional_params: JSON.parse(%({"store":false}))))["input"]
    input[1]["encrypted_content"].as_s.should eq("cipher")
    input[2]["id"].as_s.should eq("msg_1")
  end

  it "pairs normalized foreign custom calls and their outputs" do
    block = AZRC::AssistantContent.tool_call("bad id|item!", "lookup", JSON.parse(%({"input":"raw code"})))
    call = block.tool_call || raise "call"
    result = AZRC::UserContent.new(AZRC::UserContent::Kind::ToolResult, tool_result: call.result([AZRC::ToolResultContent.text("ok")]))
    request = AZRC::Request::CompletionRequest.new(chat_history: [AZRC::Message.user("q"), azure_responses_turn([block], provider: "other"), AZRC::Message.user([result])], additional_params: JSON.parse(%({"tools":[{"type":"custom","name":"lookup"}]})))
    input = azure_responses_body(request)["input"]
    input[1].should eq(JSON.parse(%({"type":"custom_tool_call","call_id":"bad_id_item","name":"lookup","input":"raw code"})))
    input[2].should eq(JSON.parse(%({"type":"custom_tool_call_output","call_id":"bad_id_item","output":"ok"})))
  end

  it "keeps leading tool results for stored continuation and reads the Chat-only Azure options" do
    %w[previous_response_id conversation].each do |key|
      request = AZRC::Request::CompletionRequest.new(chat_history: [AZRC::Message.user([AZRC::UserContent.tool_result("call_1", "done")])], additional_params: JSON.parse({key => "stored"}.to_json)).provider_option(Crig::Providers::Azure::AzureOptions.new.logprobs(true))
      body = azure_responses_body(request)
      body["input"][0]["type"].as_s.should eq("function_call_output")
      body["input"][0]["call_id"].as_s.should eq("call_1")
      body["logprobs"]?.should be_nil
    end
    azure_responses_target.continues_stored?(AZRC::Request::CompletionRequest.new(chat_history: [AZRC::Message.user("q")], additional_params: JSON.parse(%({"conversation":null})))).should be_false
  end

  it "carries image and document file IDs and applies effective-model vision" do
    image = AZRC::UserContent.new(AZRC::UserContent::Kind::Image, image: AZRC::Image.new(AZRC::DocumentSourceKind.file_id("file-image")))
    document = AZRC::UserContent.new(AZRC::UserContent::Kind::Document, document: AZRC::Document.new(AZRC::DocumentSourceKind.file_id("file-document")))
    request = AZRC::Request::CompletionRequest.new(chat_history: [AZRC::Message.user([image, document, AZRC::UserContent.image_url("https://example.invalid/image.png")])])
    input = azure_responses_body(request)["input"]
    input[0]["content"][0].should eq(JSON.parse(%({"type":"input_image","file_id":"file-image","detail":"auto"})))
    input[1]["content"][0].should eq(JSON.parse(%({"type":"input_file","file_id":"file-document"})))
    input[2]["content"][0]["image_url"].as_s.should eq("https://example.invalid/image.png")
    request = AZRC::Request::CompletionRequest.new(chat_history: [AZRC::Message.user([AZRC::UserContent.image_url("https://example.invalid/image.png")])], model: "unknown/gpt-3.5-custom")
    azure_responses_body(request)["input"][0]["content"][0]["text"].as_s.should eq(AZRC::History::USER_IMAGE_OMITTED)
  end

  it "uses wire-owned tools and carries URL images inside native function outputs" do
    wire = azure_responses_config.responses("deployment-a").with_tool(Crig::Providers::OpenAI::ResponsesToolDefinition.function("lookup", "lookup", JSON.parse(%({"type":"object"}))))
    block = AZRC::AssistantContent.tool_call("call_1", "lookup", JSON.parse("{}")).with_native(JSON.parse(%({"type":"function_call","id":"fc_1","call_id":"old","name":"lookup","arguments":"{}"})))
    call = block.tool_call || raise "call"
    image = AZRC::Image.new(AZRC::DocumentSourceKind.url("https://example.invalid/result.png"))
    result = call.result([AZRC::ToolResultContent.text("before"), AZRC::ToolResultContent.new(AZRC::ToolResultContent::Kind::Image, image: image)])
    user = AZRC::UserContent.new(AZRC::UserContent::Kind::ToolResult, tool_result: result)
    body = azure_responses_body(AZRC::Request::CompletionRequest.new(chat_history: [AZRC::Message.user("q"), azure_responses_turn([block]), AZRC::Message.user([user])]), wire)
    body["input"][1]["id"].as_s.should eq("fc_1")
    body["input"][1]["call_id"].as_s.should eq("call_1")
    body["input"][2].should eq(JSON.parse(%({"type":"function_call_output","call_id":"call_1","status":"completed","output":[{"type":"input_text","text":"before"},{"type":"input_image","image_url":"https://example.invalid/result.png","detail":"auto"}]})))
    body["tools"][0]["name"].as_s.should eq("lookup")
  end

  it "omits Chat-only Azure options while preserving explicit raw fields" do
    options = Crig::Providers::Azure::AzureOptions.new.logprobs(true).frequency_penalty(1.0).data_source(JSON.parse(%({"type":"azure_search"})))
    request = AZRC::Request::CompletionRequest.new(chat_history: [AZRC::Message.user("q")], additional_params: JSON.parse(%({"metadata":{"tenant":"raw"},"temperature":0.2}))).provider_option(options)
    body = azure_responses_body(request)
    %w[logprobs frequency_penalty data_sources].each { |key| body[key]?.should be_nil }
    body["metadata"].should eq(JSON.parse(%({"tenant":"raw"})))
    body["temperature"].as_f.should eq(0.2)
  end

  it "keeps raw input and model precedence while unioning ciphertext include" do
    request = AZRC::Request::CompletionRequest.new(chat_history: [AZRC::Message.user("q")], additional_params: JSON.parse(%({"input":[{"type":"future","raw":true}],"model":"raw","store":false,"include":["existing"],"stream":true})))
    body = azure_responses_body(request)
    body["input"].should eq(JSON.parse(%([{"type":"future","raw":true}])))
    body["model"].as_s.should eq("raw")
    body["include"].should eq(JSON.parse(%(["existing","reasoning.encrypted_content"])))
    body.as_h.has_key?("stream").should be_false
  end

  it "captures direct and routed unary and streaming requests with both Azure auth modes" do
    [false, true].each do |bearer|
      config = azure_responses_config(bearer)
      capture_azure_responses_driver(config.responses("deployment-a"), bearer)
      capture_azure_responses_driver(config.with_route(AZRW::Route::Responses).completion("deployment-a"), bearer)
    end
  end
  it "lifts leading instructions and keeps later system messages beside documents" do
    request = AZRC::Request::CompletionRequest.new([AZRC::Message.system("first"), AZRC::Message.assistant("answer"), AZRC::Message.system("later"), AZRC::Message.user("next")], documents: [AZRC::Request::Document.new("doc_1", "document body")])
    body = azure_responses_body(request)
    body["instructions"].as_s.should eq("first")
    input = body["input"].as_a
    input.map { |item| item["role"].as_s }.should eq(%w[user assistant system user])
    input[0].to_json.should contain("<file id: doc_1>")
    input.count { |item| item.to_json.includes?("<file id: doc_1>") }.should eq(1)
    input[2]["content"][0]["text"].as_s.should eq("later")
  end

  it "sanitizes strict function tools from request, raw and wire sources in order" do
    schema = JSON.parse(%({"type":"object","properties":{"q":{"type":"string"}}}))
    wire = azure_responses_config.responses("deployment-a").with_strict_tools.with_tool(Crig::Providers::OpenAI::ResponsesToolDefinition.function("wire", "wire", schema))
    request = AZRC::Request::CompletionRequest.new(chat_history: [AZRC::Message.user("q")], tools: [AZRC::ToolDefinition.new("request", "request", schema)], additional_params: JSON.parse(%({"tools":[{"type":"function","name":"raw","parameters":#{schema.to_json}},{"type":"web_search"}]})))
    body = azure_responses_body(request, wire)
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
    origin = AZRC::Origin.new("openai.responses", "azure.openai", "deployment-a")
    origin.context = AZRC::Fingerprint.of(JSON.parse(%({"old":"context"})))
    turn = AZRC::Message.assistant(AZRC::AssistantMessage.new([AZRC::AssistantContent.text("answer").with_native(item)], origin, AZRC::StopReason.stop))
    request = AZRC::Request::CompletionRequest.new(chat_history: [AZRC::Message.user("q"), turn], preamble: "new instructions")
    azure_responses_body(request)["input"][1].should eq(item)
    request = AZRC::Request::CompletionRequest.new(chat_history: [AZRC::Message.user("q"), turn], model: "other/model")
    body = azure_responses_body(request)
    body["model"].as_s.should eq("other/model")
    body["input"][1]["id"].as_s.should eq("msg_rig_1")
    body["input"][1]["content"][0]["text"].as_s.should eq("answer")
  end
end
