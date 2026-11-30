require "../../../../spec_helper"

private alias CXRC = Crig::Completion
private alias CXRW = Crig::Providers::OpenAI::Wire

private def codex_responses_config
  Crig::Providers::OpenAI::OpenAIConfig.with_key(CXRW::Dialects::CHATGPT, "codex-key")
end

private def codex_responses_turn(blocks : Array(CXRC::AssistantContent), provider : String = "chatgpt", model : String = "gpt-5.4", stop : CXRC::StopReason = CXRC::StopReason.stop)
  CXRC::Message.assistant(CXRC::AssistantMessage.new(blocks, CXRC::Origin.new("openai.responses", provider, model), stop))
end

private def codex_responses_body(request : CXRC::Request::CompletionRequest, wire = codex_responses_config.responses("gpt-5.4"))
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  wire.responses_request(prepared, true)
end

private def capture_codex_responses_driver(wire)
  [false, true].each do |streaming|
    terminal = %({"type":"response.completed","sequence_number":1,"response":{"id":"resp_codex","object":"response","created_at":0,"status":"completed","model":"reported","output":[{"type":"message","id":"msg_reply","status":"completed","role":"assistant","content":[{"type":"output_text","text":"done","annotations":[]}]}]}})
    transport = WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(terminal)])
    driver = Crig::Driver::Model.new(wire, transport)
    item = JSON.parse(%({"type":"message","id":"msg_native","phase":"commentary","vendor":"kept"}))
    request = CXRC::Request::CompletionRequest.new(chat_history: [CXRC::Message.user("q"), codex_responses_turn([CXRC::AssistantContent.text("answer").with_native(item)])])
    reply = streaming ? driver.stream(request).finish : driver.call(request)
    encoded = transport.payloads.first
    body = JSON.parse(String.new(encoded.body.bytes || raise "body"))
    body["input"][1].should eq(item)
    encoded.relaxed_content_type?.should be_true
    body["stream"].as_bool.should be_true
    body["store"].as_bool.should be_false
    encoded.request.headers["Authorization"].should eq("Bearer codex-key")
    encoded.request.headers["session_id"]?.should_not be_nil
    reply.origin.provider.should eq("chatgpt")
    reply.origin.model.should eq("gpt-5.4")
    reply.origin.response_model.should eq("reported")
  end
end

describe "Codex Responses native replay" do
  it "adopts direct and routed targets with subscription file policy" do
    config = codex_responses_config
    [config.responses("gpt-5.4").describe, config.completion("gpt-5.4").describe].each do |descriptor|
      target = descriptor.replay || raise "missing Codex Responses target"
      target.provider.should eq("chatgpt")
      target.api.as_str.should eq("openai.responses")
      target.binds_context?("gpt-5.4").should be_false
      image = CXRC::Image.new(CXRC::DocumentSourceKind.file_id("file-image"))
      target.encodes("gpt-5.4", CXRC::History::Media.new(image, CXRC::History::Place::User)).should be_false
      document = CXRC::Document.new(CXRC::DocumentSourceKind.file_id("file-document"))
      target.encodes("gpt-5.4", CXRC::History::Media.new(document)).should be_false
    end
  end

  it "forces stateless storage and unions ciphertext while preserving raw precedence" do
    request = CXRC::Request::CompletionRequest.new(chat_history: [CXRC::Message.user("q")], temperature: 0.5, max_tokens: 12, output_schema: JSON.parse(%({"type":"object"})), additional_params: JSON.parse(%({"store":true,"include":["existing"],"client_metadata":{"raw":"yes"},"max_output_tokens":99})))
    body = codex_responses_body(request)
    body["store"].as_bool.should be_false
    body["include"].should eq(JSON.parse(%(["existing","reasoning.encrypted_content"])))
    body["temperature"]?.should be_nil
    body["text"]?.should be_nil
    body["max_output_tokens"].as_i.should eq(99)
    body["client_metadata"]["raw"].as_s.should eq("yes")
  end

  it "replays own native items, rebuilds foreign items and omits failed turns" do
    item = JSON.parse(%({"type":"message","id":"msg_own","phase":"commentary","vendor":"keep"}))
    text = CXRC::AssistantContent.text("answer").with_native(item)
    request = CXRC::Request::CompletionRequest.new(chat_history: [CXRC::Message.user("q"), codex_responses_turn([text]), codex_responses_turn([text], provider: "other"), codex_responses_turn([CXRC::AssistantContent.text("failed")], stop: CXRC::StopReason.error("failed"))])
    input = codex_responses_body(request)["input"].as_a
    input.size.should eq(3)
    input[1].should eq(item)
    input[2].should eq(JSON.parse(%({"type":"message","role":"assistant","id":"msg_rig_2","status":"completed","content":[{"type":"output_text","text":"answer","annotations":[]}]})))
  end

  it "rebuilds edited text under its message id and phase" do
    original = CXRC::AssistantContent.text("answer").with_native(JSON.parse(%({"type":"message","id":"msg_own","phase":"commentary","vendor":"drop"}))).text || raise "text"
    edited = CXRC::Text.new("edited")
    edited.native = original.native
    block = CXRC::AssistantContent.new(CXRC::AssistantContent::Kind::Text, text: edited)
    input = codex_responses_body(CXRC::Request::CompletionRequest.new(chat_history: [CXRC::Message.user("q"), codex_responses_turn([block])]))["input"]
    input[1].should eq(JSON.parse(%({"type":"message","role":"assistant","id":"msg_own","phase":"commentary","status":"completed","content":[{"type":"output_text","text":"edited","annotations":[]}]})))
  end

  it "drops unresolved stateless reasoning and rebuilds the following item without its id" do
    reasoning = CXRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"type":"reasoning","id":"rs_1","summary":[]})))
    text = CXRC::AssistantContent.text("answer").with_native(JSON.parse(%({"type":"message","id":"msg_1"})))
    history = [CXRC::Message.user("q"), codex_responses_turn([reasoning, text])]
    stored = codex_responses_body(CXRC::Request::CompletionRequest.new(chat_history: history))
    stored["input"].as_a.size.should eq(2)
    stored["input"][1]["id"].as_s.should eq("msg_rig_1")
    stateless = codex_responses_body(CXRC::Request::CompletionRequest.new(chat_history: history, additional_params: JSON.parse(%({"store":true}))))
    stateless["input"].as_a.size.should eq(2)
    stateless["input"][1]["id"].as_s.should eq("msg_rig_1")
    cipher = reasoning.with_native(JSON.parse(%({"type":"reasoning","id":"rs_1","encrypted_content":"cipher","summary":[]})))
    input = codex_responses_body(CXRC::Request::CompletionRequest.new(chat_history: [CXRC::Message.user("q"), codex_responses_turn([cipher, text])], additional_params: JSON.parse(%({"store":true}))))["input"]
    input[1]["encrypted_content"].as_s.should eq("cipher")
    input[2]["id"].as_s.should eq("msg_1")
  end

  it "pairs normalized foreign custom calls and their outputs" do
    block = CXRC::AssistantContent.tool_call("bad id|item!", "lookup", JSON.parse(%({"input":"raw code"})))
    call = block.tool_call || raise "call"
    result = CXRC::UserContent.new(CXRC::UserContent::Kind::ToolResult, tool_result: call.result([CXRC::ToolResultContent.text("ok")]))
    request = CXRC::Request::CompletionRequest.new(chat_history: [CXRC::Message.user("q"), codex_responses_turn([block], provider: "other"), CXRC::Message.user([result])], additional_params: JSON.parse(%({"tools":[{"type":"custom","name":"lookup"}]})))
    input = codex_responses_body(request)["input"]
    input[1].should eq(JSON.parse(%({"type":"custom_tool_call","call_id":"bad_id_item","name":"lookup","input":"raw code"})))
    input[2].should eq(JSON.parse(%({"type":"custom_tool_call_output","call_id":"bad_id_item","output":"ok"})))
  end

  it "sanitizes strict function tools from request, raw and wire sources in order" do
    schema = JSON.parse(%({"type":"object","properties":{"q":{"type":"string"}}}))
    wire = codex_responses_config.responses("gpt-5.4").with_strict_tools.with_tool(Crig::Providers::OpenAI::ResponsesToolDefinition.function("wire", "wire", schema))
    request = CXRC::Request::CompletionRequest.new(chat_history: [CXRC::Message.user("q")], tools: [CXRC::ToolDefinition.new("request", "request", schema)], additional_params: JSON.parse(%({"tools":[{"type":"function","name":"raw","parameters":#{schema.to_json}},{"type":"web_search"}]})))
    body = codex_responses_body(request, wire)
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
    origin = CXRC::Origin.new("openai.responses", "chatgpt", "gpt-5.4")
    origin.context = CXRC::Fingerprint.of(JSON.parse(%({"old":"context"})))
    turn = CXRC::Message.assistant(CXRC::AssistantMessage.new([CXRC::AssistantContent.text("answer").with_native(item)], origin, CXRC::StopReason.stop))
    request = CXRC::Request::CompletionRequest.new(chat_history: [CXRC::Message.user("q"), turn], preamble: "new instructions")
    codex_responses_body(request)["input"][1].should eq(item)
    request = CXRC::Request::CompletionRequest.new(chat_history: [CXRC::Message.user("q"), turn], model: "other/model")
    body = codex_responses_body(request)
    body["model"].as_s.should eq("other/model")
    body["input"][1]["id"].as_s.should eq("msg_rig_1")
    body["input"][1]["content"][0]["text"].as_s.should eq("answer")
  end

  it "captures configured direct and routed unary and streaming native input" do
    config = codex_responses_config
    capture_codex_responses_driver(config.responses("gpt-5.4"))
    capture_codex_responses_driver(config.completion("gpt-5.4"))
  end

  it "downgrades subscription file IDs and lifts every system instruction once" do
    image = CXRC::UserContent.new(CXRC::UserContent::Kind::Image, image: CXRC::Image.new(CXRC::DocumentSourceKind.file_id("file-image")))
    document = CXRC::UserContent.new(CXRC::UserContent::Kind::Document, document: CXRC::Document.new(CXRC::DocumentSourceKind.file_id("file-doc")))
    request = CXRC::Request::CompletionRequest.new(chat_history: [CXRC::Message.system("first"), CXRC::Message.user([image, document]), CXRC::Message.system("later")])
    body = codex_responses_body(request)
    body["input"].to_json.should_not contain("file_id")
    body["input"].to_json.should contain(CXRC::History::IMAGE_UNSENDABLE)
    body["instructions"].as_s.should eq("#{Crig::Providers::ChatGPT::DEFAULT_INSTRUCTIONS}\n\nfirst\n\nlater")
    expect_raises(Crig::EncodeError, /non-system item/) do
      codex_responses_body(CXRC::Request::CompletionRequest.new(chat_history: [CXRC::Message.system("only")]))
    end
  end

  it "does not read another provider's OpenAI option entry" do
    request = CXRC::Request::CompletionRequest.new(chat_history: [CXRC::Message.user("q")])
    baseline = codex_responses_body(request)
    option = Crig::Providers::OpenAI::OpenAiOptions.new.prompt_cache_key("k")
    codex_responses_body(request.provider_option(option)).should eq(baseline)
  end

  it "adds the ChatGPT prompt cache key without changing its baseline body" do
    request = CXRC::Request::CompletionRequest.new(chat_history: [CXRC::Message.user("q")])
    baseline = codex_responses_body(request).as_h.dup
    baseline["prompt_cache_key"] = JSON::Any.new("k")
    codex_responses_body(request.provider_option(Crig::Providers::ChatGPT::ChatGptOptions.new.prompt_cache_key("k"))).should eq(JSON::Any.new(baseline))
  end

  it "adds ChatGPT client metadata without changing its baseline body" do
    request = CXRC::Request::CompletionRequest.new(chat_history: [CXRC::Message.user("q")])
    baseline = codex_responses_body(request).as_h.dup
    baseline["client_metadata"] = JSON.parse(%({"x":"y"}))
    codex_responses_body(request.provider_option(Crig::Providers::ChatGPT::ChatGptOptions.new.client_metadata("x", "y"))).should eq(JSON::Any.new(baseline))
  end

  it "adds ChatGPT access programs without changing its baseline body" do
    request = CXRC::Request::CompletionRequest.new(chat_history: [CXRC::Message.user("q")])
    baseline = codex_responses_body(request).as_h.dup
    baseline["access_programs"] = JSON.parse(%({"cyber":"standard"}))
    option = Crig::Providers::ChatGPT::ChatGptOptions.new.access_programs(Crig::Providers::OpenAI::AccessPrograms.cyber(Crig::Providers::OpenAI::CyberAccess::Standard))
    codex_responses_body(request.provider_option(option)).should eq(JSON::Any.new(baseline))
  end

  it "sends native input through the public model in both modes with account identity" do
    terminal = %({"type":"response.completed","sequence_number":1,"response":{"id":"resp_public","object":"response","created_at":0,"status":"completed","model":"gpt-5.4","output":[{"type":"message","id":"msg_reply","status":"completed","role":"assistant","content":[{"type":"output_text","text":"done","annotations":[]}]}]}})
    server = LocalSpecServer.start do |context|
      context.response.content_type = "text/event-stream"
      context.response.print("data: #{terminal}\n\n")
    end
    server = server || raise "loopback unavailable"
    begin
      model = Crig::Providers::ChatGPT::Client.new("public-token", "account-test", server.base_url).completion_model("gpt-5.4")
      item = JSON.parse(%({"type":"message","id":"msg_native","phase":"commentary","vendor":"kept"}))
      request = CXRC::Request::CompletionRequest.new(chat_history: [CXRC::Message.user("q"), codex_responses_turn([CXRC::AssistantContent.text("answer").with_native(item)])])
      model.completion(request).choice.first.text.try(&.text).should eq("done")
      model.stream(request).each_item { |_| }
      server.requests.size.should eq(2)
      sessions = server.requests.map do |record|
        body = JSON.parse(record.body)
        body["input"][1].should eq(item)
        body["stream"].as_bool.should be_true
        body["store"].as_bool.should be_false
        record.headers["Authorization"].should eq("Bearer public-token")
        record.headers["ChatGPT-Account-ID"].should eq("account-test")
        record.headers["originator"].should eq(Crig::Providers::ChatGPT::DEFAULT_ORIGINATOR)
        record.headers["session_id"]
      end
      sessions.uniq.size.should eq(2)
    ensure
      server.close
    end
  end
end
