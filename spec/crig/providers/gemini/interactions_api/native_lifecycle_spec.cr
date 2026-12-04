require "../../../../support/gemini_interactions_native"

private alias IL = GeminiInteractionsNative

describe "Interactions lifecycle and stored-history originals" do
  it "uses all documented terminal and failure statuses including provider error details" do
    {"completed" => "stop", "requires_action" => "tool_calls", "incomplete" => "length", "budget_exceeded" => "length"}.each do |status, reason|
      response = IL.whole([] of JSON::Any, status)
      response.finish_reason.not_nil!.to_wire.should eq(reason)
      response.error.should be_nil
    end
    %w[failed cancelled in_progress queued].each do |status|
      response = gemini_interactions_unary({"status" => status, "errors" => [{"message" => "first"}, {"message" => "second"}], "steps" => [] of JSON::Any}.to_json)
      response.error.should_not be_nil
      if %w[failed cancelled].includes?(status)
        response.error.to_s.should contain("first; second")
      else
        response.error.to_s.should contain("read while #{status}")
      end
    end
    gemini_interactions_unary(%({"steps":[]})).error.to_s.should contain("no status")
  end

  it "restores the resumed reply's model and signed thought for both read modes" do
    thought = JSON.parse(%({"type":"thought","signature":"c2lnX3Jlc3VtZQ=="}))
    output = JSON.parse(%({"type":"model_output","content":[{"type":"text","text":"done"}]}))
    resume = IL::G::GeminiConfig.new("k").interaction("int_1")
    [false, true].each do |streamed|
      frames = if streamed
                 [%({"event_type":"interaction.created","interaction":{"model":"#{IL::MODEL}","status":"in_progress"}}),
                  {"event_type" => "step.start", "index" => 0, "step" => thought}.to_json,
                  %({"event_type":"step.stop","index":0}),
                  {"event_type" => "step.start", "index" => 1, "step" => output}.to_json,
                  %({"event_type":"step.stop","index":1}),
                  %({"event_type":"interaction.completed","interaction":{"id":"int_1","status":"completed"}})]
               else
                 [{"id" => "int_1", "model" => IL::MODEL, "status" => "completed", "steps" => [thought, output]}.to_json]
               end
      transport = WireSpecStreamTransport.new(frames.map { |frame| Crig::HttpClient::WireFrame.text(frame) })
      driver = Crig::Driver::Model.new(resume, transport)
      response = streamed ? driver.stream(IL.request).finish : driver.call(IL.request)
      response.origin.model.should eq(IL::MODEL)
      IL.replayed(response).should eq([thought, output])
    end
  end

  it "classifies models exactly like GenerateContent including aliases and prefixed versions" do
    %w[gemini-flash-latest models/gemini-2.5-flash gemini-3-flash-preview claude-sonnet-4].each do |model|
      target = IL.wire(model).replay_target
      rest = IL::G::GeminiConfig.new("k").completion(model).replay_target
      target.accepts(model).should eq(rest.accepts(model))
    end
    IL.wire.replay_target.accepts("models/gemini-2.5-flash").tool_result_images?.should be_false
  end

  it "sends multipart results to Gemini 2 as one string" do
    call = IL::C::ToolCall.new("c_1", IL::C::ToolFunction.new("read", JSON.parse("{}")), provider: IL::C::ProviderCallId.new("c_1"))
    [[IL::C::ToolResultContent.text("line one"), IL::C::ToolResultContent.text("line two")], [IL::C::ToolResultContent.text("line one"), IL::C::ToolResultContent.image_base64("aW1n", IL::C::ImageMediaType::PNG)]].each do |parts|
      request = IL.request([IL::C::Message.user("q"), IL::C::Message.from(call), IL::C::Message.from(call.result(parts)), IL::C::Message.user("next")])
      request.tools << IL::C::ToolDefinition.new("read", "read", JSON.parse("{}"))
      step = IL.sent(request, "gemini-2.5-flash")["input"].as_a.find { |step| step["type"].as_s == "function_result" }.not_nil!
      step["result"].as_s.should start_with("line one")
    end
  end
end
