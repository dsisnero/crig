require "../../../../spec_helper"

private alias RNC = Crig::Completion
private alias RNW = Crig::Providers::OpenAI::Wire

private def responses_native_config
  Crig::Providers::OpenAI::OpenAIConfig.with_key(RNW::Dialects::OPENAI, "key").with_route(RNW::Route::Responses)
end

private def responses_native_turn(blocks : Array(RNC::AssistantContent), provider : String = "openai", model : String = "gpt-5.4", stop : RNC::StopReason = RNC::StopReason.stop)
  RNC::Message.assistant(RNC::AssistantMessage.new(blocks, RNC::Origin.new("openai.responses", provider, model), stop))
end

private def responses_native_body(history : Array(RNC::Message), additional : JSON::Any? = nil, model : String? = nil, tools = [] of RNC::ToolDefinition)
  wire = responses_native_config.responses("gpt-5.4")
  request = RNC::Request::CompletionRequest.new(chat_history: history, model: model, additional_params: additional, tools: tools)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

private def capture_responses_native_driver(wire)
  [false, true].each do |streaming|
    reply = %({"id":"resp_1","object":"response","created_at":0,"status":"completed","model":"reported","output":[{"type":"message","id":"msg_reply","status":"completed","role":"assistant","content":[{"type":"output_text","text":"done","annotations":[]}]}]})
    frame = streaming ? %({"type":"response.completed","sequence_number":1,"response":#{reply}}) : reply
    transport = WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(frame)])
    driver = Crig::Driver::Model.new(wire, transport)
    item = JSON.parse(%({"type":"message","id":"msg_own","role":"assistant","content":[{"type":"output_text","text":"answer","annotations":[]}],"vendor":"kept"}))
    turn = responses_native_turn([RNC::AssistantContent.text("answer").with_native(item)], model: "effective")
    request = RNC::Request::CompletionRequest.new(chat_history: [RNC::Message.user("q"), turn], preamble: "rules", model: "effective")
    response = streaming ? driver.stream(request).finish : driver.call(request)
    encoded = transport.payloads.first
    body = JSON.parse(String.new(encoded.body.bytes || raise "body"))
    encoded.request.resource.should eq("/v1/responses")
    body["input"][1].should eq(item)
    body["instructions"].as_s.should eq("rules")
    body["model"].as_s.should eq("effective")
    body["stream"]?.should eq(streaming ? JSON::Any.new(true) : nil)
    response.origin.api.as_str.should eq("openai.responses")
    response.origin.provider.should eq("openai")
    response.origin.model.should eq("effective")
    response.origin.response_model.should eq("reported")
  end
end

describe "OpenAI Responses native replay" do
  it "exposes its replay contract on configured direct and routed descriptors" do
    config = responses_native_config
    [config.responses("gpt-5.4").describe, config.completion("gpt-5.4").describe].each do |descriptor|
      target = descriptor.replay || raise "missing Responses replay target"
      target.api.as_str.should eq("openai.responses")
      target.provider.should eq("openai")
      target.model.should eq("gpt-5.4")
      target.call_id_slot.should eq("/call_id")
      target.binds_context?("gpt-5.4").should be_false
    end
  end

  it "replays matching native items verbatim and rebuilds foreign and failed turns" do
    item = JSON.parse(%({"type":"message","id":"msg_original","phase":"commentary","role":"assistant","status":"completed","content":[{"type":"output_text","text":"answer","annotations":[]}],"vendor":"kept"}))
    text = RNC::AssistantContent.text("answer").with_native(item)
    body = responses_native_body([RNC::Message.user("q"), responses_native_turn([text])])
    body["input"][1].should eq(item)
    body = responses_native_body([RNC::Message.user("q"), responses_native_turn([text], provider: "other"), responses_native_turn([RNC::AssistantContent.text("failed")], stop: RNC::StopReason.error("failed"))])
    body["input"].as_a.size.should eq(2)
    body["input"][1].should eq(JSON.parse(%({"type":"message","role":"assistant","id":"msg_rig_1","status":"completed","content":[{"type":"output_text","text":"answer","annotations":[]}]})))
  end

  it "rebuilds edited text under its message identity and phase" do
    text = RNC::AssistantContent.text("answer").with_native(JSON.parse(%({"type":"message","id":"msg_original","phase":"commentary","vendor":"drop"}))).text || raise "text"
    edited = RNC::Text.new("edited")
    edited.native = text.native
    block = RNC::AssistantContent.new(RNC::AssistantContent::Kind::Text, text: edited)
    body = responses_native_body([RNC::Message.user("q"), responses_native_turn([block])])
    body["input"][1].should eq(JSON.parse(%({"type":"message","role":"assistant","id":"msg_original","phase":"commentary","status":"completed","content":[{"type":"output_text","text":"edited","annotations":[]}]})))
  end

  it "keeps reasoning dependent on the following native item and drops unresolvable stateless pairs" do
    reasoning = RNC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"type":"reasoning","id":"rs_1","summary":[{"type":"summary_text","text":"plan"}]})))
    text = RNC::AssistantContent.text("answer").with_native(JSON.parse(%({"type":"message","id":"msg_1","role":"assistant","content":[{"type":"output_text","text":"answer","annotations":[]}]})))
    history = [RNC::Message.user("q"), responses_native_turn([reasoning, text])]
    stored = responses_native_body(history)
    stored["input"][1]["id"].as_s.should eq("rs_1")
    stateless = responses_native_body(history, JSON.parse(%({"store":false})))
    stateless["input"].as_a.size.should eq(2)
    stateless["input"][1]["id"].as_s.should eq("msg_rig_1")
    unpaired = responses_native_body([RNC::Message.user("q"), responses_native_turn([reasoning, RNC::AssistantContent.text("canonical")])])
    unpaired["input"].as_a.size.should eq(2)
    unpaired["input"][1]["content"][0]["text"].as_s.should eq("canonical")
    encrypted = reasoning.with_native(JSON.parse(%({"type":"reasoning","id":"rs_1","encrypted_content":"cipher","summary":[]})))
    stateless = responses_native_body([RNC::Message.user("q"), responses_native_turn([encrypted, text])], JSON.parse(%({"store":false})))
    stateless["input"][1]["encrypted_content"].as_s.should eq("cipher")
    stateless["input"][2]["id"].as_s.should eq("msg_1")
  end

  it "pairs native call ids and results while the call's kind overrides a custom tool declaration" do
    block = RNC::AssistantContent.tool_call("call_1", "lookup", JSON.parse(%({"q":1}))).with_native(JSON.parse(%({"type":"function_call","id":"fc_1","call_id":"old","name":"lookup","arguments":"{}","status":"completed"})))
    call = block.tool_call || raise "call"
    result = RNC::UserContent.new(RNC::UserContent::Kind::ToolResult, tool_result: call.result([RNC::ToolResultContent.text("ok")]))
    body = responses_native_body([RNC::Message.user("q"), responses_native_turn([block]), RNC::Message.user([result])], JSON.parse(%({"tools":[{"type":"custom","name":"lookup"}]})))
    body["input"][1]["id"].as_s.should eq("fc_1")
    body["input"][1]["call_id"].as_s.should eq("call_1")
    body["input"][2].should eq(JSON.parse(%({"type":"function_call_output","call_id":"call_1","output":"ok","status":"completed"})))
  end

  it "normalizes foreign call ids once and emits custom calls and matching outputs" do
    block = RNC::AssistantContent.tool_call("bad id|item!", "lookup", JSON.parse(%({"input":"raw code"})))
    call = block.tool_call || raise "call"
    result = RNC::UserContent.new(RNC::UserContent::Kind::ToolResult, tool_result: call.result([RNC::ToolResultContent.text("ok")]))
    body = responses_native_body([RNC::Message.user("q"), responses_native_turn([block], provider: "other"), RNC::Message.user([result])], JSON.parse(%({"tools":[{"type":"custom","name":"lookup"}]})))
    body["input"][1].should eq(JSON.parse(%({"type":"custom_tool_call","call_id":"bad_id_item","name":"lookup","input":"raw code"})))
    body["input"][2].should eq(JSON.parse(%({"type":"custom_tool_call_output","call_id":"bad_id_item","output":"ok"})))
  end

  it "preserves leading results only for non-null stored continuations including typed options" do
    result = RNC::UserContent.tool_result("call_1", "done")
    ["previous_response_id", "conversation"].each do |key|
      body = responses_native_body([RNC::Message.user([result])], JSON.parse({key => "stored"}.to_json), tools: [RNC::ToolDefinition.new("f", "A tool", JSON.parse(%({"type":"object"})))])
      body["input"][0]["type"].as_s.should eq("function_call_output")
      body["input"][0]["call_id"].as_s.should eq("call_1")
    end
    wire = responses_native_config.responses("gpt-5.4")
    request = RNC::Request::CompletionRequest.new(chat_history: [RNC::Message.user([result])]).provider_option(Crig::Providers::OpenAI::OpenAiOptions.new.conversation("conv_1"))
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    body = JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
    body["conversation"].as_s.should eq("conv_1")
    body["input"][0]["type"].as_s.should eq("function_call_output")
    target = wire.describe.replay || raise "target"
    target.continues_stored?(RNC::Request::CompletionRequest.new(chat_history: [RNC::Message.user("q")], additional_params: JSON.parse(%({"conversation":null})))).should be_false
  end

  it "keeps raw input and model precedence and unions ciphertext include after merging" do
    input = JSON.parse(%([{"type":"future_input","vendor":"raw"}]))
    body = responses_native_body([RNC::Message.user("q")], JSON.parse(%({"input":#{input.to_json},"model":"raw","store":false,"include":["message.output_text.logprobs"],"stream":true})))
    body["input"].should eq(input)
    body["model"].as_s.should eq("raw")
    body["include"].should eq(JSON.parse(%(["message.output_text.logprobs","reasoning.encrypted_content"])))
    body.as_h.has_key?("stream").should be_false
  end

  it "uses effective model media and tool policy without binding items to the prompt" do
    wire = responses_native_config.responses("gpt-5.4")
    target = wire.describe.replay || raise "target"
    target.accepts("O1-MINI-custom").tools?.should be_false
    target.accepts("o1-preview").tools?.should be_false
    target.accepts("gpt-5.4").tools?.should be_true
    body = responses_native_body([RNC::Message.user([RNC::UserContent.image_url("https://example.invalid/a.png"), RNC::UserContent.document_base64("AAAA", RNC::DocumentMediaType::PDF), RNC::UserContent.audio_base64("AAAA", RNC::AudioMediaType::WAV)])])
    body["input"][0]["content"][0].should eq(JSON.parse(%({"type":"input_image","image_url":"https://example.invalid/a.png","detail":"auto"})))
    body["input"][1]["content"][0].should eq(JSON.parse(%({"type":"input_file","file_data":"data:application/pdf;base64,AAAA","filename":"document.pdf"})))
    body["input"][2]["content"][0]["text"].as_s.should eq(RNC::History::AUDIO_UNSENDABLE)
  end

  it "rebuilds edited reasoning with ciphertext and edited calls with only valid item ids" do
    original = RNC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"type":"reasoning","id":"rs_1","encrypted_content":"cipher","vendor":"drop"}))).reasoning || raise "reasoning"
    edited = RNC::Reasoning.new([RNC::ReasoningContent.summary("changed")])
    edited.native = original.native
    reasoning = RNC::AssistantContent.new(RNC::AssistantContent::Kind::Reasoning, reasoning: edited)
    text = RNC::AssistantContent.text("answer").with_native(JSON.parse(%({"type":"message","id":"msg_1"})))
    body = responses_native_body([RNC::Message.user("q"), responses_native_turn([reasoning, text])], JSON.parse(%({"store":false})))
    body["input"][1].should eq(JSON.parse(%({"type":"reasoning","id":"rs_1","encrypted_content":"cipher","summary":[{"type":"summary_text","text":"changed"}]})))
    ["fc_valid", "wrong_prefix", "fc_#{"x" * 64}"].each do |item_id|
      original_call = RNC::AssistantContent.tool_call("call_1", "lookup", JSON.parse("{}")).with_native(JSON.parse({"type" => "function_call", "id" => item_id, "vendor" => "drop"}.to_json)).tool_call || raise "call"
      edited_call = RNC::ToolCall.new("call_1", RNC::ToolFunction.new("lookup", JSON.parse(%({"edited":true}))))
      edited_call.native = original_call.native
      block = RNC::AssistantContent.new(RNC::AssistantContent::Kind::ToolCall, tool_call: edited_call)
      result = RNC::UserContent.new(RNC::UserContent::Kind::ToolResult, tool_result: edited_call.result([RNC::ToolResultContent.text("ok")]))
      body = responses_native_body([RNC::Message.user("q"), responses_native_turn([block]), RNC::Message.user([result])], JSON.parse(%({"tools":[{"type":"function","name":"lookup"}]})))
      call_item = body["input"][1]
      call_item["arguments"].as_s.should eq(%({"edited":true}))
      call_item["id"]?.should eq(item_id == "fc_valid" ? JSON::Any.new(item_id) : nil)
      call_item.as_h.has_key?("vendor").should be_false
    end
  end

  it "counts wire tools and preserves replayable opaque input in order" do
    wire = responses_native_config.responses("gpt-5.4").with_tool(Crig::Providers::OpenAI::ResponsesToolDefinition.function("lookup", "lookup", JSON.parse(%({"type":"object"}))))
    call = RNC::AssistantContent.tool_call("call", "lookup", JSON.parse("{}"))
    opaque_item = JSON.parse(%({"type":"web_search_call","id":"ws_1","action":{"query":"q"}}))
    opaque = RNC::AssistantContent.opaque(RNC::Opaque.new(opaque_item, replay: true))
    request = RNC::Request::CompletionRequest.new(chat_history: [RNC::Message.user("q"), responses_native_turn([opaque, call])])
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    body = wire.responses_request(prepared, false)
    body["input"][1].should eq(opaque_item)
    body["input"][2]["type"].as_s.should eq("function_call")
    body["tools"][0]["name"].as_s.should eq("lookup")
  end

  it "keeps same-model native items across context changes and rebuilds on the effective model" do
    item = JSON.parse(%({"type":"message","id":"msg_1","content":[{"type":"output_text","text":"answer","annotations":[]}]}))
    turn = RNC::AssistantMessage.new([RNC::AssistantContent.text("answer").with_native(item)], RNC::Origin.new("openai.responses", "openai", "gpt-5.4"), RNC::StopReason.stop)
    origin = turn.origin || raise "origin"
    origin.context = RNC::Fingerprint.of(JSON.parse(%({"old":"context"})))
    turn = RNC::AssistantMessage.new(turn.content, origin, turn.stop)
    body = responses_native_body([RNC::Message.system("new prompt"), RNC::Message.user("q"), RNC::Message.assistant(turn)])
    body["input"][1].should eq(item)
    body = responses_native_body([RNC::Message.user("q"), RNC::Message.assistant(turn)], model: "different")
    body["model"].as_s.should eq("different")
    body["input"][1]["id"].as_s.should eq("msg_rig_1")
  end

  it "carries file-id images in tool results and preserves mixed output boundaries" do
    block = RNC::AssistantContent.tool_call("call_1", "lookup", JSON.parse("{}"))
    call = block.tool_call || raise "call"
    image = RNC::Image.new(RNC::DocumentSourceKind.file_id("file-image"))
    result = call.result([RNC::ToolResultContent.text("before"), RNC::ToolResultContent.new(RNC::ToolResultContent::Kind::Image, image: image), RNC::ToolResultContent.json(JSON.parse(%({"after":true})))])
    user = RNC::UserContent.new(RNC::UserContent::Kind::ToolResult, tool_result: result)
    body = responses_native_body([RNC::Message.user("q"), responses_native_turn([block]), RNC::Message.user([user])], JSON.parse(%({"tools":[{"type":"function","name":"lookup"}]})))
    output = body["input"][2]["output"].as_a
    output.size.should eq(3)
    output[0].should eq(JSON.parse(%({"type":"input_text","text":"before"})))
    output[1].should eq(JSON.parse(%({"type":"input_image","file_id":"file-image","detail":"auto"})))
    output[2]["text"].as_s.should eq(%({"after":true}))
  end

  # Pinned responses_api/tests.rs::foreign_call_ids_are_normalized_as_pi_normalizes_them.
  it "normalizes the original pi call-id table including truncation and empty legal ids" do
    target = responses_native_config.responses("gpt-5.4").describe.replay || raise "target"
    long = "call_#{"a" * 80}"
    {"call_1" => "call_1", "toolu_01|fc_abc" => "toolu_01_fc_abc", "call.with spaces.." => "call_with_spaces", long => long[0, 64]}.each do |id, expected|
      target.normalize_tool_call_id(id, "gpt-5.4", nil).should eq(expected)
    end
    target.normalize_tool_call_id("!!!", "gpt-5.4", nil).should eq(Crig::Providers::Internal::WireIds.short_hash("!!!"))
  end

  # Pinned responses_api/tests.rs::a_stored_continuation_keeps_the_results_of_the_stored_calls.
  it "rejects a lone stored result once its continuation is removed" do
    tool = RNC::ToolDefinition.new("lookup", "Look something up", JSON.parse(%({"type":"object"})))
    history = [RNC::Message.user([RNC::UserContent.tool_result("call_1", "sunny")])]
    body = responses_native_body(history, JSON.parse(%({"previous_response_id":"resp_1","store":true})), tools: [tool])
    body["input"][0]["type"].as_s.should eq("function_call_output")
    body["input"][0]["call_id"].as_s.should eq("call_1")
    body["previous_response_id"].as_s.should eq("resp_1")
    expect_raises(Crig::ProviderError, "request has an empty chat history") do
      responses_native_body(history, tools: [tool])
    end
  end

  it "captures native input on both direct and routed unary and streaming drivers" do
    capture_responses_native_driver(responses_native_config.responses("handle"))
    capture_responses_native_driver(responses_native_config.completion("handle"))
  end
end
