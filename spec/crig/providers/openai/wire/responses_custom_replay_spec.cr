require "../../../../spec_helper"

private alias CURC = Crig::Completion
private alias CURW = Crig::Providers::OpenAI::Wire
private alias CURContract = CURW::ResponsesContract
private alias CURPlacement = Crig::Providers::OpenAI::SystemInstructionsPlacement

private def custom_responses_config(contract : CURContract, placement : CURPlacement = CURPlacement::Instructions, file_ids : Bool = false)
  quirks = CURW::Quirks.new(
    chat: CURW::Chat::Quirks.new(accepts_file_ids: file_ids),
    default_instructions: "gateway rules",
    responses: CURW::ResponsesQuirks.new(path: "/custom/responses", contract: contract, system_instructions: placement, strict_tools_by_default: true),
  )
  dialect = CURW::Dialect.new("custom.#{contract.to_s.downcase}", "https://custom.invalid/base", "CUSTOM_TEST_KEY", quirks: quirks)
  Crig::Providers::OpenAI::OpenAIConfig.with_key(dialect, "custom-key")
end

private def custom_responses_turn(blocks : Array(CURC::AssistantContent), provider : String, model : String = "gpt-4o", stop : CURC::StopReason = CURC::StopReason.stop)
  CURC::Message.assistant(CURC::AssistantMessage.new(blocks, CURC::Origin.new("openai.responses", provider, model), stop))
end

private def custom_responses_body(request : CURC::Request::CompletionRequest, wire)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  wire.responses_request(prepared, false)
end

private def capture_custom_responses(wire, contract : CURContract)
  wire = wire.with_headers do |provider, request, headers|
    provider.headers.each { |name, value| headers[name] = value }
    headers["X-Prepared-Turns"] = request.chat_history.size.to_s
    headers["X-Prepared-Preamble"] = request.preamble.nil?.to_s
  end
  [false, true].each do |streaming|
    document = %({"id":"resp_custom","object":"response","created_at":0,"status":"completed","model":"reported","output":[{"type":"message","id":"msg_reply","status":"completed","role":"assistant","content":[{"type":"output_text","text":"done","annotations":[]}]}]})
    sse = streaming || contract.codex?
    frame = sse ? %({"type":"response.completed","sequence_number":1,"response":#{document}}) : document
    transport = WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(frame)])
    driver = Crig::Driver::Model.new(wire, transport)
    item = JSON.parse(%({"type":"message","id":"msg_native","phase":"commentary","vendor":"kept"}))
    request = CURC::Request::CompletionRequest.new(chat_history: [CURC::Message.user("q"), custom_responses_turn([CURC::AssistantContent.text("answer").with_native(item)], wire.provider.dialect.name, "effective"), custom_responses_turn([CURC::AssistantContent.text("failed")], wire.provider.dialect.name, "effective", CURC::StopReason.error("failed"))], model: "effective", preamble: "caller rules")
    reply = streaming ? driver.stream(request).finish : driver.call(request)
    encoded = transport.payloads.first
    body = JSON.parse(String.new(encoded.body.bytes || raise "body"))
    encoded.request.resource.should eq("/base/custom/responses")
    encoded.request.headers["Authorization"].should eq("Bearer custom-key")
    encoded.request.headers["X-Prepared-Turns"].should eq("3")
    encoded.request.headers["X-Prepared-Preamble"].should eq("true")
    encoded.relaxed_content_type?.should eq(contract.codex?)
    encoded.framing.sse?.should eq(sse)
    body["input"].as_a.size.should eq(2)
    body["input"][1].should eq(item)
    body["model"].as_s.should eq("effective")
    body["instructions"].as_s.should eq("gateway rules\n\ncaller rules")
    body["stream"]?.should eq(sse ? JSON::Any.new(true) : nil)
    reply.origin.provider.should eq(wire.provider.dialect.name)
    reply.origin.model.should eq("effective")
    reply.origin.response_model.should eq("reported")
  end
end

describe "Custom Responses native replay" do
  CURContract.values.each do |contract|
    it "attaches a target for custom #{contract} direct and explicitly routed wires" do
      config = custom_responses_config(contract)
      config.completion("gpt-4o").route.chat?.should be_true
      [config.responses("gpt-4o").describe, config.with_route(CURW::Route::Responses).completion("gpt-4o").describe].each do |descriptor|
        target = descriptor.replay || raise "missing custom Responses target"
        target.provider.should eq(config.dialect.name)
        target.model.should eq("gpt-4o")
        target.api.as_str.should eq("openai.responses")
        target.call_id_slot.should eq("/call_id")
        target.binds_context?("gpt-4o").should be_false
        target.needs_next?(JSON.parse(%({"type":"reasoning"}))).should be_true
        target.identity(JSON.parse(%({"type":"message","id":"msg_1","phase":"commentary","discard":true}))).should eq(JSON.parse(%({"type":"message","id":"msg_1","phase":"commentary"})).as_h)
        descriptor.capabilities.completion.composes_native_output_with_tools?.should eq(!contract.xai?)
      end
    end

    it "captures both custom #{contract} doors and driver modes" do
      config = custom_responses_config(contract)
      capture_custom_responses(config.responses("gpt-4o"), contract)
      capture_custom_responses(config.with_route(CURW::Route::Responses).completion("gpt-4o"), contract)
    end

    it "replays own custom #{contract} history and rebuilds foreign, stale and failed history" do
      wire = custom_responses_config(contract).responses("gpt-4o")
      item = JSON.parse(%({"type":"message","id":"msg_own","phase":"commentary","vendor":"kept"}))
      text = CURC::AssistantContent.text("answer").with_native(item)
      history = [CURC::Message.user("q"), custom_responses_turn([text], wire.provider_name), custom_responses_turn([text], "foreign"), custom_responses_turn([text], wire.provider_name, "old-model"), custom_responses_turn([text], wire.provider_name, stop: CURC::StopReason.error("failed"))]
      input = custom_responses_body(CURC::Request::CompletionRequest.new(chat_history: history), wire)["input"]
      input.as_a.size.should eq(4)
      input[1].should eq(item)
      [2, 3].each do |index|
        input[index]["id"].as_s.should eq("msg_rig_#{index}")
        input[index]["content"][0]["text"].as_s.should eq("answer")
        input[index]["vendor"]?.should be_nil
      end
    end
  end

  it "honors each custom contract's model vision and configured file-ID policy" do
    CURContract.values.each do |contract|
      [false, true].each do |file_ids|
        target = custom_responses_config(contract, file_ids: file_ids).responses("gpt-4o").describe.replay || raise "target"
        image = CURC::Image.new(CURC::DocumentSourceKind.file_id("file-image"))
        document = CURC::Document.new(CURC::DocumentSourceKind.file_id("file-doc"))
        [CURC::History::Place::User, CURC::History::Place::ToolResult].each do |place|
          target.encodes("gpt-4o", CURC::History::Media.new(image, place)).should eq(file_ids && !contract.xai?)
        end
        target.encodes("gpt-4o", CURC::History::Media.new(image, CURC::History::Place::Assistant)).should be_false
        target.encodes("gpt-4o", CURC::History::Media.new(document)).should eq(file_ids)
        model = contract.xai? ? "vendor/grok-3-mini" : "vendor/gpt-3.5-custom"
        target.accepts(model).user_images?.should be_false
        target.accepts("vendor/unknown-model").user_images?.should be_true
      end
    end
  end

  it "uses custom instruction placement independently of the contract" do
    CURPlacement.values.each do |placement|
      wire = custom_responses_config(CURContract::Openai, placement).responses("gpt-4o")
      request = CURC::Request::CompletionRequest.new(chat_history: [CURC::Message.system("first"), CURC::Message.user("q"), CURC::Message.system("later")])
      body = custom_responses_body(request, wire)
      systems = body["input"].as_a.select { |item| item["role"]?.try(&.as_s?) == "system" }
      case placement
      in .instructions?
        body["instructions"].as_s.should eq("gateway rules\n\nfirst")
        systems.size.should eq(1)
      in .all_instructions?
        body["instructions"].as_s.should eq("gateway rules\n\nfirst\n\nlater")
        systems.should be_empty
      in .input_system_messages?
        body["instructions"].as_s.should eq("gateway rules")
        systems.size.should eq(2)
      end
    end
  end

  it "forces the custom Codex storage rewrite after raw merge and remains stateless" do
    wire = custom_responses_config(CURContract::Codex).responses("gpt-4o")
    reasoning = CURC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"type":"reasoning","id":"rs_1","summary":[]})))
    text = CURC::AssistantContent.text("answer").with_native(JSON.parse(%({"type":"message","id":"msg_own"})))
    request = CURC::Request::CompletionRequest.new(chat_history: [CURC::Message.user("q"), custom_responses_turn([reasoning, text], wire.provider_name)], temperature: 0.5, max_tokens: 10, output_schema: JSON.parse(%({"type":"object"})), additional_params: JSON.parse(%({"store":true,"include":["existing"],"client_metadata":{"raw":"kept"},"max_output_tokens":99})))
    body = custom_responses_body(request, wire)
    body["input"].as_a.size.should eq(2)
    body["input"][1]["id"].as_s.should eq("msg_rig_1")
    body["store"].as_bool.should be_false
    body["include"].should eq(JSON.parse(%(["existing","reasoning.encrypted_content"])))
    body["client_metadata"]["raw"].as_s.should eq("kept")
    body["max_output_tokens"].as_i.should eq(99)
    body["temperature"]?.should be_nil
    body["text"]?.should be_nil
  end

  it "uses configured strict wire tools and normalizes foreign call/result pairs" do
    wire = custom_responses_config(CURContract::Openai).responses("gpt-4o").with_tool(Crig::Providers::OpenAI::ResponsesToolDefinition.function("lookup", "lookup", JSON.parse(%({"type":"object","properties":{"q":{"type":"string"}}}))))
    call = CURC::AssistantContent.tool_call("bad id|item!", "lookup", JSON.parse(%({"q":"hi"})))
    result = CURC::UserContent.tool_result("bad id|item!", "done")
    request = CURC::Request::CompletionRequest.new(chat_history: [CURC::Message.user("q"), custom_responses_turn([call], "foreign"), CURC::Message.user([result])])
    body = custom_responses_body(request, wire)
    body["input"][1]["call_id"].as_s.should eq("bad_id_item")
    body["input"][2]["call_id"].as_s.should eq("bad_id_item")
    body["tools"][0]["strict"].as_bool.should be_true
    body["tools"][0]["parameters"]["additionalProperties"].as_bool.should be_false
    body["tools"][0]["parameters"]["required"].should eq(JSON.parse(%(["q"])))
    continuation = CURC::Request::CompletionRequest.new(chat_history: [CURC::Message.user([CURC::UserContent.tool_result("call_1", "done")])], additional_params: JSON.parse(%({"previous_response_id":"resp_0","input":[{"type":"future","raw":true}],"model":"raw","stream":true})))
    raw = custom_responses_body(continuation, wire)
    raw["input"].should eq(JSON.parse(%([{"type":"future","raw":true}])))
    raw["model"].as_s.should eq("raw")
    raw["stream"]?.should be_nil
  end
end
