require "../../../../support/gemini_interactions_native"

private alias ID = GeminiInteractionsNative

private def interaction_start(index, step)
  {"event_type" => "step.start", "index" => index, "step" => step}.to_json
end

private def interaction_delta(index, delta)
  {"event_type" => "step.delta", "index" => index, "delta" => delta}.to_json
end

private def interaction_stop(index)
  {"event_type" => "step.stop", "index" => index}.to_json
end

private def interaction_completed
  %({"event_type":"interaction.completed","interaction":{"id":"int_1","model":"#{ID::MODEL}","status":"completed"}})
end

describe ID::G::Interactions::InteractionsDecoder do
  it "never classifies a tagged event as a whole resource and fails a missing index during decode" do
    frame = ID::G::Interactions::InteractionsFrame
    classified = frame.classify(%({"event_type":"step.stop","status":"completed"}))
    classified.kind.known?.should be_true
    classified.known.not_nil!.kind.sse?.should be_true
    expect_raises(Crig::ProviderError, /names no step index/) do
      gemini_interactions_stream([%({"event_type":"step.stop","status":"completed"})])
    end
    frame.classify(%({"event_type":"something.future","status":"completed"})).kind.unknown?.should be_true
    frame.classify("not json").kind.corrupt?.should be_true
    frame.classify(%({"status":"completed","steps":[]})).known.not_nil!.kind.whole?.should be_true
    frame.classify(%({"event_type":"interaction.status_update","status":"in_progress"})).kind.known?.should be_true
  end

  it "folds a thought start and its summary exactly like the whole interaction" do
    thought = JSON.parse(%({"type":"thought","signature":"sig","summary":[{"type":"text","text":"plan"}]}))
    whole = ID.whole([thought])
    streamed = gemini_interactions_stream([interaction_start(0, thought), interaction_stop(0), interaction_completed], ID::MODEL)
    streamed.choice.should eq(whole.choice)
    streamed.choice.first.reasoning.not_nil!.text.should eq("plan")
    ID.replayed(streamed).should eq([thought])
  end

  it "agrees for a whole interaction and its streamed indexed steps" do
    thought = JSON.parse(%({"type":"thought","signature":"sig"}))
    output = JSON.parse(%({"type":"model_output","content":[{"type":"text","text":"hello"}]}))
    whole = ID.whole([thought, output])
    frames = [interaction_start(0, JSON.parse(%({"type":"thought"}))),
              interaction_delta(0, JSON.parse(%({"type":"thought_signature","signature":"sig"}))), interaction_stop(0),
              interaction_start(1, JSON.parse(%({"type":"model_output"}))),
              interaction_delta(1, JSON.parse(%({"type":"text","text":"hel"}))),
              interaction_delta(1, JSON.parse(%({"type":"text","text":"lo"}))), interaction_stop(1), interaction_completed]
    streamed = gemini_interactions_stream(frames, ID::MODEL)
    streamed.choice.should eq(whole.choice)
    ID.replayed(streamed).should eq([thought, output])
    streamed.raw["steps"].should eq(JSON::Any.new([thought, output]))
  end

  it "reads every output content kind and replays its original single-item step" do
    samples = JSON.parse(%([{"type":"text","text":"hello"},{"type":"image","uri":"https://example.com/a.png","mime_type":"image/png"},{"type":"image","mime_type":"image/png"},{"type":"audio","data":"YQ==","mime_type":"audio/wav"},{"type":"video","uri":"https://example.com/a.mp4"},{"type":"document","data":"YQ==","mime_type":"application/pdf"},{"type":"x_rig_invented"}])).as_a
    samples.each_with_index do |item, index|
      step = JSON.parse({"type" => "model_output", "content" => [item]}.to_json)
      response = ID.whole([step])
      response.choice.first.kind.to_s.should eq(index == 0 ? "Text" : index == 1 ? "Image" : "Opaque")
      if index > 1
        response.choice.first.opaque.not_nil!.replay?.should be_true
        response.choice.first.opaque.not_nil!.item.should eq(step)
      end
      ID.replayed(response).should eq([step])
    end
  end

  it "never concatenates announced arguments with fragments and preserves the wire identity" do
    [true, false].each do |fragments|
      frames = [interaction_start(1, JSON.parse(%({"arguments":{"x":7},"id":"fc_1","name":"add","type":"function_call"})))]
      frames << interaction_delta(1, JSON.parse(%({"type":"arguments_delta","arguments":"{\\"x\\":1}"}))) if fragments
      frames.concat([interaction_stop(1), interaction_completed])
      response = gemini_interactions_stream(frames, ID::MODEL)
      call = response.tool_calls.first
      call.function.arguments.should eq(JSON.parse(fragments ? %({"x":1}) : %({"x":7})))
      call.id.wire.should eq("fc_1")
      call.id.local?.should be_false
      response.choice.first.native_item.not_nil!["id"].as_s.should eq("fc_1")
      response.choice.first.native_item.should_not be_nil
    end
  end

  it "keeps canonical open calls but no provider item when no step.stop arrives" do
    frames = [interaction_start(1, JSON.parse(%({"arguments":{},"id":"fc_1","name":"get_weather","type":"function_call"}))),
              interaction_delta(1, JSON.parse(%({"type":"arguments_delta","arguments":"{\\"city\\":\\"Paris\\"}"}))), interaction_completed]
    response = gemini_interactions_stream(frames, ID::MODEL)
    response.tool_calls.first.function.arguments.should eq(JSON.parse(%({"city":"Paris"})))
    response.choice.first.native_item.should be_nil
  end

  it "ends on an in-band error without reading later frames" do
    stream = gemini_interactions_stream_items([
      interaction_delta(0, JSON.parse(%({"type":"text","text":"hi"}))),
      %({"event_type":"error","error":{"code":"internal","message":"boom"}}),
      interaction_delta(0, JSON.parse(%({"type":"text","text":"dead"}))),
      %({"event_type":"something.future","payload":{"x":1}}), interaction_completed,
    ])
    items, error = gemini_interactions_drain(stream)
    gemini_interactions_texts(items).should eq(["hi"])
    items.any?(&.kind.unknown?).should be_false
    error.not_nil!.kind.provider_response?.should be_true
  end

  it "supports resumed thought summaries, signature-only thoughts and deltas without a start" do
    [true, false].each do |summary|
      frames = [] of String
      if summary
        frames << interaction_delta(0, JSON.parse(%({"type":"thought_summary","content":{"type":"text","text":"think1 "}})))
        frames << interaction_delta(0, JSON.parse(%({"type":"thought_summary","content":{"type":"text","text":"think2"}})))
      end
      frames << interaction_delta(0, JSON.parse(%({"type":"thought_signature","signature":"sig-only"})))
      frames.concat([interaction_stop(0), interaction_delta(1, JSON.parse(%({"type":"text","text":"answer"}))), interaction_stop(1), interaction_completed])
      response = gemini_interactions_stream(frames, ID::MODEL)
      response.choice.first.reasoning.not_nil!.text.should eq(summary ? "think1 think2" : "")
      response.choice.first.native_item.not_nil!["signature"].as_s.should eq("sig-only")
      response.choice.last.text.not_nil!.text.should eq("answer")
    end
  end
end
