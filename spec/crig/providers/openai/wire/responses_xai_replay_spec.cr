require "../../../../spec_helper"

private alias XRC = Crig::Completion
private alias XRW = Crig::Providers::OpenAI::Wire

private def xai_responses_config
  Crig::Providers::OpenAI::OpenAIConfig.with_key(XRW::Dialects::XAI, "xai-key")
end

private def xai_responses_target
  xai_responses_config.responses("grok-4").describe.replay || raise "missing xAI Responses replay target"
end

private def xai_responses_turn(blocks : Array(XRC::AssistantContent), provider : String = "xai", model : String = "grok-4", stop : XRC::StopReason = XRC::StopReason.stop)
  XRC::Message.assistant(XRC::AssistantMessage.new(blocks, XRC::Origin.new("openai.responses", provider, model), stop))
end

private def xai_responses_body(request : XRC::Request::CompletionRequest, wire = xai_responses_config.responses("grok-4"))
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  wire.responses_request(prepared, false)
end

private def capture_xai_responses_driver(wire)
  [false, true].each do |streaming|
    reply = %({"id":"resp_xai","object":"response","created_at":0,"status":"completed","model":"reported","output":[{"type":"message","id":"msg_reply","status":"completed","role":"assistant","content":[{"type":"output_text","text":"done","annotations":[]}]}]})
    frame = streaming ? %({"type":"response.completed","sequence_number":1,"response":#{reply}}) : reply
    transport = WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(frame)])
    driver = Crig::Driver::Model.new(wire, transport)
    item = JSON.parse(%({"type":"message","id":"msg_native","phase":"commentary","role":"assistant","content":[{"type":"output_text","text":"answer","annotations":[]}],"vendor":"kept"}))
    request = XRC::Request::CompletionRequest.new(chat_history: [XRC::Message.user("q"), xai_responses_turn([XRC::AssistantContent.text("answer").with_native(item)], model: "effective")], preamble: "rules", model: "effective")
    reply = streaming ? driver.stream(request).finish : driver.call(request)
    encoded = transport.payloads.first
    body = JSON.parse(String.new(encoded.body.bytes || raise "body"))
    encoded.request.resource.should eq("/v1/responses")
    encoded.request.headers["Authorization"].should eq("Bearer xai-key")
    body["input"][0]["role"].as_s.should eq("system")
    body["input"][0]["content"][0]["text"].as_s.should eq("rules")
    body["input"][2].should eq(item)
    body.as_h.has_key?("instructions").should be_false
    body["model"].as_s.should eq("effective")
    body["stream"]?.should eq(streaming ? JSON::Any.new(true) : nil)
    reply.origin.api.as_str.should eq("openai.responses")
    reply.origin.provider.should eq("xai")
    reply.origin.model.should eq("effective")
    reply.origin.response_model.should eq("reported")
  end
end

describe "xAI Responses native replay" do
  it "adopts the configured direct and default routed Responses descriptors" do
    [xai_responses_config.responses("grok-4").describe, xai_responses_config.completion("grok-4").describe].each do |descriptor|
      target = descriptor.replay || raise "missing xAI Responses replay target"
      target.api.as_str.should eq("openai.responses")
      target.provider.should eq("xai")
      target.model.should eq("grok-4")
      target.call_id_slot.should eq("/call_id")
      target.binds_context?("grok-4").should be_false
      descriptor.capabilities.completion.composes_native_output_with_tools?.should be_false
    end
  end

  it "reads the xAI catalog and documented vision fallback past a vendor prefix" do
    target = xai_responses_target
    %w[GROK-2-custom grok-3-custom grok-code-custom vendor/grok-3-custom].each do |model|
      target.accepts(model).user_images?.should be_false
      target.accepts(model).tool_result_images?.should be_false
    end
    %w[grok-2-vision-custom vendor/grok-4-custom unknown].each do |model|
      target.accepts(model).user_images?.should be_true
      target.accepts(model).tool_result_images?.should be_true
      target.accepts(model).assistant_images?.should be_false
    end
  end

  it "refuses image file IDs in both places while carrying document file IDs" do
    target = xai_responses_target
    image = XRC::Image.new(XRC::DocumentSourceKind.file_id("file-image"))
    [XRC::History::Place::User, XRC::History::Place::ToolResult].each do |place|
      target.encodes("grok-4", XRC::History::Media.new(image, place)).should be_false
    end
    document = XRC::Document.new(XRC::DocumentSourceKind.file_id("file-document"))
    target.encodes("grok-4", XRC::History::Media.new(document)).should be_true
  end
  it "replays own native items, rebuilds foreign items and omits failed turns" do
    item = JSON.parse(%({"type":"message","id":"msg_own","phase":"commentary","vendor":"keep"}))
    text = XRC::AssistantContent.text("answer").with_native(item)
    request = XRC::Request::CompletionRequest.new(chat_history: [XRC::Message.user("q"), xai_responses_turn([text]), xai_responses_turn([text], provider: "other"), xai_responses_turn([XRC::AssistantContent.text("failed")], stop: XRC::StopReason.error("failed"))])
    input = xai_responses_body(request)["input"].as_a
    input.size.should eq(3)
    input[1].should eq(item)
    input[2].should eq(JSON.parse(%({"type":"message","role":"assistant","id":"msg_rig_2","status":"completed","content":[{"type":"output_text","text":"answer","annotations":[]}]})))
  end

  it "rebuilds edited text under its message id and phase" do
    original = XRC::AssistantContent.text("answer").with_native(JSON.parse(%({"type":"message","id":"msg_own","phase":"commentary","vendor":"drop"}))).text || raise "text"
    edited = XRC::Text.new("edited")
    edited.native = original.native
    block = XRC::AssistantContent.new(XRC::AssistantContent::Kind::Text, text: edited)
    input = xai_responses_body(XRC::Request::CompletionRequest.new(chat_history: [XRC::Message.user("q"), xai_responses_turn([block])]))["input"]
    input[1].should eq(JSON.parse(%({"type":"message","role":"assistant","id":"msg_own","phase":"commentary","status":"completed","content":[{"type":"output_text","text":"edited","annotations":[]}]})))
  end

  it "drops unresolved stateless reasoning and rebuilds the following item without its id" do
    reasoning = XRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"type":"reasoning","id":"rs_1","summary":[]})))
    text = XRC::AssistantContent.text("answer").with_native(JSON.parse(%({"type":"message","id":"msg_1"})))
    history = [XRC::Message.user("q"), xai_responses_turn([reasoning, text])]
    stored = xai_responses_body(XRC::Request::CompletionRequest.new(chat_history: history))
    stored["input"][1]["id"].as_s.should eq("rs_1")
    stateless = xai_responses_body(XRC::Request::CompletionRequest.new(chat_history: history, additional_params: JSON.parse(%({"store":false}))))
    stateless["input"].as_a.size.should eq(2)
    stateless["input"][1]["id"].as_s.should eq("msg_rig_1")
    cipher = reasoning.with_native(JSON.parse(%({"type":"reasoning","id":"rs_1","encrypted_content":"cipher","summary":[]})))
    input = xai_responses_body(XRC::Request::CompletionRequest.new(chat_history: [XRC::Message.user("q"), xai_responses_turn([cipher, text])], additional_params: JSON.parse(%({"store":false}))))["input"]
    input[1]["encrypted_content"].as_s.should eq("cipher")
    input[2]["id"].as_s.should eq("msg_1")
  end

  it "pairs normalized foreign custom calls and their outputs" do
    block = XRC::AssistantContent.tool_call("bad id|item!", "lookup", JSON.parse(%({"input":"raw code"})))
    call = block.tool_call || raise "call"
    result = XRC::UserContent.new(XRC::UserContent::Kind::ToolResult, tool_result: call.result([XRC::ToolResultContent.text("ok")]))
    request = XRC::Request::CompletionRequest.new(chat_history: [XRC::Message.user("q"), xai_responses_turn([block], provider: "other"), XRC::Message.user([result])], additional_params: JSON.parse(%({"tools":[{"type":"custom","name":"lookup"}]})))
    input = xai_responses_body(request)["input"]
    input[1].should eq(JSON.parse(%({"type":"custom_tool_call","call_id":"bad_id_item","name":"lookup","input":"raw code"})))
    input[2].should eq(JSON.parse(%({"type":"custom_tool_call_output","call_id":"bad_id_item","output":"ok"})))
  end

  it "keeps leading tool results for stored continuation and reads the xAI typed options" do
    %w[previous_response_id conversation].each do |key|
      request = XRC::Request::CompletionRequest.new(chat_history: [XRC::Message.user([XRC::UserContent.tool_result("call_1", "done")])], additional_params: JSON.parse({key => "stored"}.to_json)).provider_option(Crig::Providers::XAI::XaiOptions.new.prompt_cache_key("cache"))
      body = xai_responses_body(request)
      body["input"][0]["type"].as_s.should eq("function_call_output")
      body["input"][0]["call_id"].as_s.should eq("call_1")
      body["prompt_cache_key"].as_s.should eq("cache")
    end
    xai_responses_target.continues_stored?(XRC::Request::CompletionRequest.new(chat_history: [XRC::Message.user("q")], additional_params: JSON.parse(%({"conversation":null})))).should be_false
  end

  it "downgrades image file IDs but carries document IDs and vision URLs" do
    image = XRC::UserContent.new(XRC::UserContent::Kind::Image, image: XRC::Image.new(XRC::DocumentSourceKind.file_id("file-image")))
    document = XRC::UserContent.new(XRC::UserContent::Kind::Document, document: XRC::Document.new(XRC::DocumentSourceKind.file_id("file-document")))
    request = XRC::Request::CompletionRequest.new(chat_history: [XRC::Message.user([image, document, XRC::UserContent.image_url("https://example.invalid/image.png")])])
    input = xai_responses_body(request)["input"]
    input[0]["content"][0]["text"].as_s.should eq(XRC::History::IMAGE_UNSENDABLE)
    input[1]["content"][0].should eq(JSON.parse(%({"type":"input_file","file_id":"file-document"})))
    input[2]["content"][0]["image_url"].as_s.should eq("https://example.invalid/image.png")
    request = XRC::Request::CompletionRequest.new(chat_history: [XRC::Message.user([XRC::UserContent.image_url("https://example.invalid/image.png")])], model: "vendor/grok-3-custom")
    xai_responses_body(request)["input"][0]["content"][0]["text"].as_s.should eq(XRC::History::USER_IMAGE_OMITTED)
  end

  it "uses wire-owned tools and carries URL images inside native function outputs" do
    wire = xai_responses_config.responses("grok-4").with_tool(Crig::Providers::OpenAI::ResponsesToolDefinition.function("lookup", "lookup", JSON.parse(%({"type":"object"}))))
    block = XRC::AssistantContent.tool_call("call_1", "lookup", JSON.parse("{}")).with_native(JSON.parse(%({"type":"function_call","id":"fc_1","call_id":"old","name":"lookup","arguments":"{}"})))
    call = block.tool_call || raise "call"
    image = XRC::Image.new(XRC::DocumentSourceKind.url("https://example.invalid/result.png"))
    result = call.result([XRC::ToolResultContent.text("before"), XRC::ToolResultContent.new(XRC::ToolResultContent::Kind::Image, image: image)])
    user = XRC::UserContent.new(XRC::UserContent::Kind::ToolResult, tool_result: result)
    body = xai_responses_body(XRC::Request::CompletionRequest.new(chat_history: [XRC::Message.user("q"), xai_responses_turn([block]), XRC::Message.user([user])]), wire)
    body["input"][1]["id"].as_s.should eq("fc_1")
    body["input"][1]["call_id"].as_s.should eq("call_1")
    body["input"][2].should eq(JSON.parse(%({"type":"function_call_output","call_id":"call_1","status":"completed","output":[{"type":"input_text","text":"before"},{"type":"input_image","image_url":"https://example.invalid/result.png","detail":"auto"}]})))
    body["tools"][0]["name"].as_s.should eq("lookup")
  end

  it "keeps raw input and model precedence while unioning ciphertext include" do
    request = XRC::Request::CompletionRequest.new(chat_history: [XRC::Message.user("q")], additional_params: JSON.parse(%({"input":[{"type":"future","raw":true}],"model":"raw","store":false,"include":["existing"],"stream":true})))
    body = xai_responses_body(request)
    body["input"].should eq(JSON.parse(%([{"type":"future","raw":true}])))
    body["model"].as_s.should eq("raw")
    body["include"].should eq(JSON.parse(%(["existing","reasoning.encrypted_content"])))
    body.as_h.has_key?("stream").should be_false
  end

  it "captures native input on actual direct and routed unary and streaming drivers" do
    capture_xai_responses_driver(xai_responses_config.responses("handle"))
    capture_xai_responses_driver(xai_responses_config.completion("handle"))
  end
end
