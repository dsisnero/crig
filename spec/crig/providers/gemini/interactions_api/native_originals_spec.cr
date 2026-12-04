require "../../../../support/gemini_interactions_native"

private alias IX = GeminiInteractionsNative

private def originals_event(type : String, index : Int32, field : String, value : JSON::Any)
  {"event_type" => type, "index" => index, field => value}.to_json
end

describe "exact Interactions native original fixtures" do
  it "agrees for thought, hosted search and annotated model output in both modes" do
    thought = JSON.parse(%({"type":"thought","signature":"sig","summary":[{"type":"text","text":"plan"}]}))
    search = JSON.parse(%({"type":"google_search_call","id":"call_1","signature":"s","arguments":{"queries":["euro 2024"]},"search_type":"web_search"}))
    output = JSON.parse(%({"type":"model_output","content":[{"type":"text","text":"Spain won.","annotations":[{"start_index":0,"end_index":5,"source":"https://example.com"}]}]}))
    frames = [originals_event("step.start", 0, "step", JSON.parse(%({"type":"thought"}))),
              originals_event("step.delta", 0, "delta", JSON.parse(%({"type":"thought_summary","content":{"type":"text","text":"plan"}}))),
              originals_event("step.delta", 0, "delta", JSON.parse(%({"type":"thought_signature","signature":"sig"}))), %({"event_type":"step.stop","index":0}),
              originals_event("step.start", 1, "step", JSON.parse(%({"type":"google_search_call","id":"call_1","signature":""}))),
              originals_event("step.delta", 1, "delta", search), %({"event_type":"step.stop","index":1}),
              originals_event("step.start", 2, "step", output), %({"event_type":"step.stop","index":2}),
              %({"event_type":"interaction.completed","interaction":{"model":"#{IX::MODEL}","status":"completed"}})]
    whole = IX.whole([thought, search, output])
    streamed = gemini_interactions_stream(frames, IX::MODEL)
    streamed.choice.should eq(whole.choice)
    IX.replayed(streamed).should eq([thought, search, output])
  end

  it "agrees for streamed mixed output and preserves each complete content item" do
    items = JSON.parse(%([{"type":"text","text":"Here it is."},{"type":"image","data":"aW1n","mime_type":"image/png"},{"type":"audio","data":"YXVk","mime_type":"audio/wav"}])).as_a
    frames = [originals_event("step.start", 0, "step", JSON.parse(%({"type":"model_output"}))),
              originals_event("step.delta", 0, "delta", JSON.parse(%({"type":"text","text":"Here "}))),
              originals_event("step.delta", 0, "delta", JSON.parse(%({"type":"text","text":"it is."}))),
              originals_event("step.delta", 0, "delta", items[1]), originals_event("step.delta", 0, "delta", items[2]),
              %({"event_type":"step.stop","index":0}), %({"event_type":"interaction.completed","interaction":{"model":"#{IX::MODEL}","status":"completed"}})]
    whole = IX.whole([JSON.parse({"type" => "model_output", "content" => items}.to_json)])
    streamed = gemini_interactions_stream(frames, IX::MODEL)
    streamed.choice.should eq(whole.choice)
    IX.replayed(streamed).should eq(IX.replayed(whole))
  end

  it "sends a foreign model only the canonical tool turn, without a signature-only thought" do
    steps = JSON.parse(%([{"signature":"c2ln","type":"thought"},{"arguments":{"x":7,"y":11},"id":"call_217140","name":"add","type":"function_call"}])).as_a
    response = IX.whole(steps, "requires_action")
    result = IX::C::Message.from(response.tool_calls.first.result([IX::C::ToolResultContent.json(JSON.parse(%({"sum":18})))]))
    request = IX.request([IX::C::Message.user("Add 7 and 11."), response.message.not_nil!, result])
    request.tools << IX::C::ToolDefinition.new("add", "Add two numbers.", JSON.parse("{}"))
    sent = IX.sent(request, "gemini-3-pro-preview")["input"].as_a
    sent[1].should eq(steps[1])
    sent.size.should eq(3)
  end

  it "sends results only when a previous stored interaction holds their calls" do
    result = IX::C::Message.from(IX::C::ToolResult.new(Crig::Completion::CallId.from_wire("c_1"), "add", [IX::C::ToolResultContent.text("18")]))
    [true, false].each do |stored|
      params = stored ? JSON.parse(%({"previous_interaction_id":"int_0"})) : nil
      request = IX.request([result, IX::C::Message.user("next")], params)
      request.tools << IX::C::ToolDefinition.new("add", "add", JSON.parse("{}"))
      IX.sent(request)["input"].as_a.any? { |step| step["type"].as_s == "function_result" }.should eq(stored)
    end
  end

  it "reads lenient usage on a completed event and leaves absent counters absent" do
    frames = [%({"event_type":"interaction.completed","interaction":{"status":"completed","usage":{"total_input_tokens":"10","total_output_tokens":5,"total_thought_tokens":[1]},"tools":[{"type":"x_rig_tool"}],"response_modalities":["x_rig_modality"]}})]
    response = gemini_interactions_stream(frames, IX::MODEL)
    response.usage.input_tokens.should eq(10)
    response.usage.output_tokens.should eq(5)
    response.usage.reasoning_tokens.should be_nil
    response.usage.total_tokens.should eq(15)
    empty = IX::G::Interactions::InteractionsFields.usage(JSON.parse(%({"total_thought_tokens":4,"total_tool_use_tokens":2})))
    empty.input_tokens.should be_nil
    empty.output_tokens.should be_nil
    empty.total_tokens.should be_nil
    empty.reasoning_tokens.should eq(4)
    empty.tool_use_prompt_tokens.should eq(2)
  end

  it "preserves a step's id after editing its canonical text and discards stale provider fields" do
    step = JSON.parse(%({"type":"model_output","id":"s_1","future":1,"content":[{"type":"text","text":"old"}]}))
    response = IX.whole([step])
    text = response.choice.first.text.not_nil!
    text.text = "edited"
    response.choice[0] = IX::C::AssistantContent.new(IX::C::AssistantContent::Kind::Text, text: text)
    IX.replayed(response).should eq([JSON.parse(%({"type":"model_output","id":"s_1","content":[{"type":"text","text":"edited"}]}))])
  end
end
