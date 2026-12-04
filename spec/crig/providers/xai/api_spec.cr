require "../../../spec_helper"

private alias XAC = Crig::Completion

private def xai_api_turn(blocks : Array(XAC::AssistantContent))
  XAC::Message.assistant(XAC::AssistantMessage.new(blocks, XAC::Origin.new("openai.responses", "xai", "grok-4"), XAC::StopReason.stop))
end

private def xai_api_body(request : XAC::Request::CompletionRequest, strict : Bool = false)
  wire = Crig::Providers::OpenAI::OpenAIConfig.with_key(Crig::Providers::OpenAI::Wire::Dialects::XAI, "key").responses("grok-4")
  wire = wire.with_strict_tools if strict
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  wire.responses_request(prepared, false)
end

private def xai_api_tool
  XAC::ToolDefinition.new("my_tool", "tool", JSON.parse(%({"type":"object"})))
end

describe "xAI native Responses API" do
  it "preserves native encrypted reasoning without leaking it into summary text" do
    item = JSON.parse(%({"type":"reasoning","id":"rs_2","summary":[{"type":"summary_text","text":"explain"}],"encrypted_content":"opaque-redacted"}))
    reasoning = XAC::AssistantContent.reasoning("explain").with_native(item)
    text = XAC::AssistantContent.text("answer").with_native(JSON.parse(%({"type":"message","id":"msg_2"})))
    input = xai_api_body(XAC::Request::CompletionRequest.new(chat_history: [XAC::Message.user("q"), xai_api_turn([reasoning, text])]))["input"]
    input[1].should eq(item)
    input[1]["summary"].as_a.map { |entry| entry["text"].as_s }.should eq(["explain"])
    input[1]["encrypted_content"].as_s.should eq("opaque-redacted")
  end

  it "replays native empty reasoning without error" do
    item = JSON.parse(%({"type":"reasoning","id":"rs_empty","summary":[]}))
    reasoning = XAC::AssistantContent.reasoning("").with_native(item)
    text = XAC::AssistantContent.text("answer").with_native(JSON.parse(%({"type":"message","id":"msg_2"})))
    input = xai_api_body(XAC::Request::CompletionRequest.new(chat_history: [XAC::Message.user("q"), xai_api_turn([reasoning, text])]))["input"]
    input[1].should eq(item)
    input[1]["summary"].as_a.should be_empty
    input[1]["encrypted_content"]?.should be_nil
  end

  it "rebuilds foreign reasoning from canonical text without inventing an item id" do
    request = XAC::Request::CompletionRequest.new(chat_history: [XAC::Message.user("q"), XAC::Message.assistant(XAC::AssistantMessage.new([XAC::AssistantContent.reasoning("thinking")]))])
    input = xai_api_body(request)["input"].as_a
    input.any? { |item| item["type"].as_s == "reasoning" }.should be_false
    input[1]["content"][0]["text"].as_s.should eq("thinking")
    input[1]["id"].as_s.should eq("msg_rig_1")
  end

  it "uses snake_case call and message type tags" do
    block = XAC::AssistantContent.tool_call("call_1", "my_tool", JSON.parse(%({"arg":1})))
    body = xai_api_body(XAC::Request::CompletionRequest.new(chat_history: [XAC::Message.user("hello"), xai_api_turn([block])], tools: [xai_api_tool]))
    body["input"][0]["type"].as_s.should eq("message")
    body["input"][1]["type"].as_s.should eq("function_call")
    body["input"][1]["arguments"].as_s.should eq(%({"arg":1}))
  end

  it "replays call handles for stored user tool results" do
    request = XAC::Request::CompletionRequest.new(chat_history: [XAC::Message.tool_result(Crig::Completion::CallId.from_wire("tool_1"), "tool", "result payload")], additional_params: JSON.parse(%({"previous_response_id":"resp_1"})))
    item = xai_api_body(request)["input"][0]
    item["type"].as_s.should eq("function_call_output")
    item["call_id"].as_s.should_not be_empty
    item["output"].as_s.should eq("result payload")
  end

  it "spells assistant calls from canonical fields when no provider item exists" do
    block = XAC::AssistantContent.tool_call("tool_1", "my_tool", JSON.parse(%({"arg":"value"})))
    item = xai_api_body(XAC::Request::CompletionRequest.new(chat_history: [XAC::Message.user("q"), xai_api_turn([block])], tools: [xai_api_tool]))["input"][1]
    item["type"].as_s.should eq("function_call")
    item["call_id"].as_s.should_not be_empty
    item["name"].as_s.should eq("my_tool")
    item["arguments"].as_s.should eq(%({"arg":"value"}))
    item["id"]?.should be_nil
  end

  it "sends results before user text while preserving the user text order" do
    result = XAC::ToolResult.new(Crig::Completion::CallId.from_wire("call-id"), "tool", [XAC::ToolResultContent.json(JSON.parse(%({"ok":true})))])
    user = XAC::Message.user([XAC::UserContent.text("before"), XAC::UserContent.new(XAC::UserContent::Kind::ToolResult, tool_result: result), XAC::UserContent.text("after")])
    input = xai_api_body(XAC::Request::CompletionRequest.new(chat_history: [user], additional_params: JSON.parse(%({"conversation":"conv_1"}))))["input"].as_a
    # Pinned history.rs::close sends results first, before the user text.
    input.map { |item| item["type"].as_s }.should eq(%w[function_call_output message message])
    input[0]["call_id"].as_s.should eq("call-id")
    input[0]["output"].as_s.should eq(%({"ok":true}))
    input[1]["content"][0]["text"].as_s.should eq("before")
    input[2]["content"][0]["text"].as_s.should eq("after")
  end

  it "reports a success carrying an error envelope as the provider's failure" do
    wire = Crig::Providers::OpenAI::OpenAIConfig.with_key(Crig::Providers::OpenAI::Wire::Dialects::XAI, "key").responses("grok-4")
    transport = WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(%({"error":{"message":"no capacity","code":"overloaded"}}))])
    error = expect_raises(Crig::ProviderError, "no capacity") do
      Crig::Driver::Model.new(wire, transport).call(XAC::Request::CompletionRequest.new(chat_history: [XAC::Message.user("q")]))
    end
    error.to_s.should contain("overloaded")
  end

  it "serializes text, image, and file parts in input" do
    document = XAC::UserContent.new(XAC::UserContent::Kind::Document, document: XAC::Document.new(XAC::DocumentSourceKind.url("https://example.com/doc.pdf")))
    image = XAC::Image.new(XAC::DocumentSourceKind.url("https://example.com/cat.png"), detail: XAC::ImageDetail::High)
    user = XAC::Message.user([XAC::UserContent.text("hello"), XAC::UserContent.new(XAC::UserContent::Kind::Image, image: image), document])
    input = xai_api_body(XAC::Request::CompletionRequest.new(chat_history: [user]))["input"]
    input[0]["content"][0].should eq(JSON.parse(%({"type":"input_text","text":"hello"})))
    input[1]["content"][0].should eq(JSON.parse(%({"type":"input_image","image_url":"https://example.com/cat.png","detail":"high"})))
    input[2]["content"][0].should eq(JSON.parse(%({"type":"input_file","file_url":"https://example.com/doc.pdf"})))
  end

  it "keeps text and multimodal parts in their canonical order" do
    user = XAC::Message.user([XAC::UserContent.text("hello"), XAC::UserContent.image_url("https://example.com/cat.png")])
    input = xai_api_body(XAC::Request::CompletionRequest.new(chat_history: [user]))["input"].as_a
    input.map { |item| item["content"][0]["type"].as_s }.should eq(%w[input_text input_image])
  end

  it "serializes specific tool choices as Responses selectors" do
    request = XAC::Request::CompletionRequestBuilder.from_prompt("Use a tool.").tool(xai_api_tool).tool_choice(XAC::ToolChoice.specific(["my_tool"])).build
    xai_api_body(request)["tool_choice"].should eq(JSON.parse(%({"type":"function","name":"my_tool"})))
  end

  it "includes normalized documents in request input" do
    request = XAC::Request::CompletionRequestBuilder.from_prompt("What does glarb-glarb mean?").document(XAC::Request::Document.new("doc_1", "Definition of glarb-glarb: an ancient tool.")).build
    xai_api_body(request)["input"].as_a.any? { |item| item.to_json.includes?("glarb-glarb") }.should be_true
  end

  # Pinned wire/tests.rs::the_xai_dialect_keeps_every_system_message_in_input.
  it "keeps all system messages in input and places documents after the leading system run" do
    document = XAC::Request::Document.new("doc_1", "Definition of glarb-glarb: an ancient tool.")
    request = XAC::Request::CompletionRequest.new([XAC::Message.system("System prompt"), XAC::Message.assistant("Earlier assistant turn"), XAC::Message.system("Mid-conversation instruction"), XAC::Message.user("What is glarb-glarb?")], documents: [document])
    body = xai_api_body(request)
    body["instructions"]?.should be_nil
    input = body["input"].as_a
    input.size.should eq(5)
    input.map { |item| item["role"].as_s }.should eq(%w[system user assistant system user])
    input[1].to_json.should contain("<file id: doc_1>")
    input.count { |item| item.to_json.includes?("<file id: doc_1>") }.should eq(1)
  end

  it "normalizes strict request and raw function tools while preserving hosted tools" do
    request = XAC::Request::CompletionRequestBuilder.from_prompt("Use one of the tools.").tool(XAC::ToolDefinition.new("request_tool", "Request tool", JSON.parse(%({"type":"object","properties":{"request":{"type":"string"}}})))).additional_params(JSON.parse(%({"tools":[{"type":"function","name":"additional_tool","description":"Additional tool","parameters":{"type":"object","properties":{"additional":{"type":"string"}}}},{"type":"web_search"}]}))).build
    tools = xai_api_body(request, strict: true)["tools"].as_a
    tools.size.should eq(3)
    tools.select { |tool| tool["type"].as_s == "function" }.each do |tool|
      tool["strict"].as_bool.should be_true
      tool["parameters"]["additionalProperties"].as_bool.should be_false
      tool["parameters"]["required"].as_a.size.should eq(1)
    end
    tools[2].should eq(JSON.parse(%({"type":"web_search"})))
  end
end
