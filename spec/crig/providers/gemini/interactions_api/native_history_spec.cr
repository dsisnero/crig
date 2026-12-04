require "../../../../support/gemini_interactions_native"

private alias IN = GeminiInteractionsNative

describe "pinned Interactions native history originals" do
  it "replays each mixed output item alone, and rebuilds only canonical blocks for another model" do
    items = JSON.parse(%([{"type":"text","text":"Here it is."},{"type":"image","data":"aW1n","mime_type":"image/png"},{"type":"audio","data":"YXVk","mime_type":"audio/wav"}])).as_a
    response = IN.whole([JSON.parse({"type" => "model_output", "content" => items}.to_json)])
    response.choice.map(&.kind.to_s).should eq(["Text", "Image", "Opaque"])
    IN.replayed(response).should eq(items.map { |item| JSON.parse({"type" => "model_output", "content" => [item]}.to_json) })
    IN.replayed(response, "gemini-2.5-flash").should eq(items.first(2).map { |item| JSON.parse({"type" => "model_output", "content" => [item]}.to_json) })
  end

  it "reads unexpected types leniently and drops a nameless call" do
    response = gemini_interactions_unary(%({"id":"int_1","model":"#{IN::MODEL}","status":"completed","usage":{"total_input_tokens":"10","total_output_tokens":5,"total_thought_tokens":[1]},"tools":[{"type":"x_rig_tool"}],"response_modalities":["x_rig_modality"],"steps":[{"type":"file_search_result","result":[{"title":1}]},{"type":"function_call","id":"c_1","name":5},{"type":"model_output","content":[{"type":"text","text":"done"}]}]}), IN::MODEL)
    response.choice.map(&.kind.to_s).should eq(["Opaque", "Text"])
    response.usage.input_tokens.should eq(10)
    response.usage.output_tokens.should eq(5)
    response.usage.reasoning_tokens.should be_nil
    response.origin.api.as_str.should eq("gemini.interactions")
  end

  it "keeps stored results without a declared tool and drops orphans otherwise" do
    result = IN::C::Message.from(IN::C::ToolResult.new(Crig::Completion::CallId.from_wire("c_1"), "add", [IN::C::ToolResultContent.text("18")]))
    body = IN.sent(IN.request([result], JSON.parse(%({"previous_interaction_id":"int_0"}))))
    body["input"].should eq(JSON.parse(%([{"type":"function_result","name":"add","call_id":"c_1","result":"18"}])))
    IN.sent(IN.request([result, IN::C::Message.user("next")]))["input"].as_a.none? { |step| step["type"].as_s == "function_result" }.should be_true
  end

  it "keeps only complete provider items and canonical partial output after a cut" do
    stream = gemini_interactions_stream_items([
      %({"event_type":"step.start","index":0,"step":{"type":"model_output"}}),
      %({"event_type":"step.delta","index":0,"delta":{"type":"text","text":"partial"}}),
    ], IN::MODEL)
    expect_raises(Crig::ProviderError) { stream.finish }
    partial = stream.partial
    partial.choice.first.text.not_nil!.text.should eq("partial")
    partial.choice.first.native_item.should be_nil
  end
end
