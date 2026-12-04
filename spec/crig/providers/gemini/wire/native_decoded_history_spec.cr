require "../../../../spec_helper"
require "../../../../support/gemini_native_history"

private alias GNH = GeminiNativeHistory

describe "GenerateContent native decoded history" do
  it "preserves every part kind and unknown fields through real decode and replay in both modes" do
    parts = JSON.parse(%([
      {"thought":true,"text":"why","thoughtSignature":"c2ln"},
      {"text":"plain","futureField":1},
      {"functionCall":{"name":"lookup","args":{"q":1},"id":"c1","futureField":true},"thoughtSignature":"c2ln"},
      {"inlineData":{"mimeType":"image/png","data":"iVBORw0KGgo="}},
      {"functionResponse":{"name":"lookup","response":{"ok":true}}},
      {"fileData":{"mimeType":"application/pdf","fileUri":"gs://bucket/a.pdf"}},
      {"executableCode":{"language":"PYTHON","code":"print(1)"}},
      {"codeExecutionResult":{"outcome":"OUTCOME_OK","output":"1"}},
      {"futureKind":{"x":1}}
    ])).as_a
    whole = GNH.decode([GNH.chunk(parts, "STOP")])
    streamed = GNH.decode(parts.map { |part| GNH.chunk([part]) } + [GNH.chunk([] of JSON::Any, "STOP")], true)
    [whole, streamed].each do |response|
      response.choice.size.should eq(parts.size)
      response.choice.map { |block| block.native_item || block.opaque.try(&.item) }.should eq(parts)
      GNH.replayed(response)["contents"][1]["parts"].should eq(JSON::Any.new(parts))
    end
    streamed.choice.should eq(whole.choice)
    streamed.raw.should eq(whole.raw)
  end

  it "joins text runs and trailing signatures identically in both modes" do
    whole = GNH.decode([GNH.chunk(JSON.parse(%([{"text":"Answer","thoughtSignature":"c2ln"}])).as_a, "STOP")])
    streamed = GNH.decode([
      GNH.chunk(JSON.parse(%([{"text":"An","future":1}])).as_a),
      GNH.chunk(JSON.parse(%([{"text":"swer","future":2}])).as_a),
      GNH.chunk(JSON.parse(%([{"thoughtSignature":"c2ln"}])).as_a, "STOP"),
    ], true)
    streamed.choice.size.should eq(1)
    streamed.choice[0].text.try(&.text).should eq("Answer")
    streamed.choice[0].native_item.should eq(JSON.parse(%({"text":"Answer","future":2,"thoughtSignature":"c2ln"})))
    GNH.replayed(streamed)["contents"][1]["parts"][0]["thoughtSignature"].as_s.should eq("c2ln")
    whole.choice[0].native_item.try(&.["thoughtSignature"]).should eq(streamed.choice[0].native_item.try(&.["thoughtSignature"]))
  end

  it "keeps separately signed thoughts in separate native blocks" do
    parts = JSON.parse(%([{"thought":true,"text":"one","thoughtSignature":"b25l"},{"thought":true,"text":"two","thoughtSignature":"dHdv"},{"text":"answer"}])).as_a
    [false, true].each do |streamed|
      response = GNH.decode([GNH.chunk(parts, "STOP")], streamed)
      response.choice.map(&.native_item).should eq(parts)
      response.choice.first.reasoning.try(&.text).should eq("one")
      GNH.replayed(response)["contents"][1]["parts"].should eq(JSON::Any.new(parts))
    end
  end

  it "attaches leading and call-adjacent signatures to the neighboring block" do
    leading = GNH.decode([GNH.chunk(JSON.parse(%([{"thoughtSignature":"c2ln"},{"text":"Answer"}])).as_a, "STOP")])
    GNH.replayed(leading)["contents"][1]["parts"].should eq(JSON.parse(%([{"text":"Answer","thoughtSignature":"c2ln"}])))
    call = GNH.decode([
      GNH.chunk(JSON.parse(%([{"functionCall":{"id":"a","name":"lookup","args":{"q":1}}}])).as_a),
      GNH.chunk(JSON.parse(%([{"thoughtSignature":"c2ln"}])).as_a, "STOP"),
    ], true)
    GNH.replayed(call)["contents"][1]["parts"][0]["thoughtSignature"].as_s.should eq("c2ln")
    call.choice[0].tool_call.try(&.id.local?).should be_false
  end

  it "keeps non-object and bare opaque parts for inspection but excludes them from replay" do
    parts = JSON.parse(%([null,"stray",{"thought":true,"partMetadata":{}},{"text":"hi"}])).as_a
    response = GNH.decode([GNH.chunk(parts, "STOP")])
    response.choice.size.should eq(4)
    response.choice.first.opaque.try(&.replay?).should be_false
    GNH.replayed(response)["contents"][1]["parts"].should eq(JSON.parse(%([{"text":"hi"}])))
  end

  it "uses native provenance for cross-model canonical fallback" do
    parts = JSON.parse(%([{"thought":true,"text":"why","thoughtSignature":"c2ln"},{"text":"answer","future":1},{"executableCode":{"code":"x"}}])).as_a
    response = GNH.decode([GNH.chunk(parts, "STOP")])
    body = GNH.replayed(response, "gemini-2.5-flash")
    body["contents"][1]["parts"].should eq(JSON.parse(%([{"text":"why"},{"text":"answer"}])))
    origin = response.origin.should_not be_nil
    origin.model.should eq("gemini-3-flash-preview")
  end

  it "round-trips native signed history through storage and replay" do
    response = GNH.decode([GNH.chunk(JSON.parse(%([{"text":"answer","thoughtSignature":"c2ln","future":1}])).as_a, "STOP")])
    turn = response.message.should_not be_nil
    stored = Crig::Completion::Message.from_json(turn.to_json)
    stored.content.first.as(Crig::Completion::AssistantContent).native_item.should eq(response.choice.first.native_item)
    stored.origin.should eq(turn.origin)
  end

  it "normalizes id-less calls to request-local aliases and defaults missing args to an object" do
    response = GNH.decode([GNH.chunk(JSON.parse(%([{"functionCall":{"name":"lookup"}}])).as_a, "STOP")])
    call = response.choice.first.tool_call.should_not be_nil
    call.id.local?.should be_true
    call.function.arguments.should eq(JSON.parse("{}"))
    body = GNH.replayed(response)
    body["contents"][1]["parts"][0]["functionCall"]["id"].as_s.should eq("tool-0")
    body["contents"][2]["parts"][0]["functionResponse"]["id"].as_s.should eq("tool-0")
  end

  it "skips nameless calls and preserves unrecognized inline media as opaque data" do
    parts = JSON.parse(%([{"functionCall":{"name":"","args":{}}},{"inlineData":{"mimeType":"audio/mpeg","data":"YQ=="}},{"text":"ok"}])).as_a
    response = GNH.decode([GNH.chunk(parts, "STOP")])
    response.choice.size.should eq(2)
    response.choice.first.opaque.try(&.item).should eq(parts[1])
    GNH.replayed(response)["contents"][1]["parts"].should eq(JSON::Any.new(parts[1..]))
  end

  it "keeps unfinished text canonical when a stream ends without a provider finish" do
    stream = gemini_stream_items([GNH.chunk(JSON.parse(%([{"text":"partial","future":1}])).as_a).to_json])
    text_event = stream.next_item.should_not be_nil
    until text_event.event.try(&.event.text?)
      text_event = stream.next_item.should_not be_nil
    end
    text_event.event.try(&.text).should eq("partial")
    partial = stream.partial
    partial.choice.first.text.try(&.text).should eq("partial")
    partial.choice.first.native_item.should be_nil
    expect_raises(Crig::ProviderError) { stream.finish }
    failed = stream.partial
    failed.choice.first.native_item.should be_nil
    failed.stop.failure?.should be_true
  end
end
