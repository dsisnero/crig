require "../../../../support/cohere_native"

private alias CD = CohereNative
private alias CDC = Crig::Completion

private def cohere_content(kind : String, text : String, index = 0)
  key = kind == "thinking" ? "thinking" : "text"
  [CD.event("content-start", index, JSON.parse({"content" => {"type" => kind, key => ""}}.to_json)),
   CD.event("content-delta", index, JSON.parse({"content" => {key => text}}.to_json)), CD.event("content-end", index)]
end

private def cohere_call_events(index = 0, id = "c1", arguments = "{}")
  [CD.event("tool-call-start", index, JSON.parse({"tool_calls" => {"id" => id, "type" => "function", "function" => {"name" => "lookup", "arguments" => ""}}}.to_json)),
   CD.event("tool-call-delta", index, JSON.parse({"tool_calls" => {"function" => {"arguments" => arguments}}}.to_json)), CD.event("tool-call-end", index)]
end

describe "pinned Cohere indexed native decoder originals" do
  it "streamed_tool_calls_stream_each_argument_fragment" do
    events = [CD.event("tool-plan-delta", message: JSON.parse(%({"tool_plan":"I will"}))), CD.event("tool-plan-delta", message: JSON.parse(%({"tool_plan":" look."})))]
    opened = ->(index : Int32, id : String) { CD.event("tool-call-start", index, JSON.parse({"tool_calls" => {"id" => id, "type" => "function", "function" => {"name" => "get_weather", "arguments" => ""}}}.to_json)) }
    fragment = ->(index : Int32, text : String) { CD.event("tool-call-delta", index, JSON.parse({"tool_calls" => {"function" => {"arguments" => text}}}.to_json)) }
    events += [opened.call(0, "get_weather_1"), fragment.call(0, %({"city")), fragment.call(0, %(: "Paris"})), CD.event("tool-call-end", 0),
               opened.call(1, "get_weather_2"), fragment.call(1, %({"city": "Tokyo"})), CD.event("tool-call-end", 1)]
    transport = WireSpecStreamTransport.new(CD.stream(events, "TOOL_CALL").map { |event| Crig::HttpClient::WireFrame.text(event.to_json) })
    stream = Crig::Driver::Model.new(CD.wire, transport).stream(CD.request)
    fragments = [] of String
    reasoning = ""
    while item = stream.next_item
      if event = item.event
        fragments << (event.json || "") if event.event.arguments?
        reasoning += event.text || "" if event.event.reasoning?
      end
    end
    fragments.should eq([%({"city"), %(: "Paris"}), %({"city": "Tokyo"})])
    reasoning.should eq("I will look.")
    response = stream.finish
    response.choice.map(&.kind.to_s).should eq(%w[Reasoning ToolCall ToolCall])
    response.choice.first.native_item.try(&.["tool_plan"].as_s).should eq("I will look.")
    paris, tokyo = response.tool_calls
    paris.function.arguments_value.should eq(JSON.parse(%({"city":"Paris"})))
    paris.native.try(&.item).should eq(JSON.parse(%({"id":"get_weather_1","type":"function","function":{"name":"get_weather","arguments":"{\\"city\\": \\"Paris\\"}"}})))
    tokyo.id.wire.should eq("get_weather_2")
    response.finish_reason.try(&.kind.tool_calls?).should be_true
  end

  it "streamed_citations_attach_to_the_part_they_cite" do
    citation = JSON.parse(%({"type":"TEXT_CONTENT","content_index":1,"start":0,"end":4,"text":"Café","sources":[{"type":"document","id":"d"}]}))
    events = cohere_content("text", "first", 0) + cohere_content("text", "Café.", 1)
    events << CD.event("citation-start", 0, JSON::Any.new({"citations" => citation}))
    response = CD.decode(CD.stream(events), true)
    response.choice[0].text.try(&.citations.empty?).should be_true
    text = response.choice[1].text.should_not be_nil
    text.cited(text.citations.first).should eq("Café")
    response.choice[1].native_item.try(&.["citations"][0]).should eq(citation)
  end

  it "a_citation_of_no_block_is_dropped" do
    events = cohere_content("text", "ok")
    events << CD.event("citation-start", 0, JSON.parse(%({"citations":{"content_index":8,"start":0,"end":1}})))
    response = CD.decode(CD.stream(events), true)
    response.choice.first.text.try(&.citations.empty?).should be_true
    response.choice.first.native_item.try(&.["citations"]?).should be_nil
  end

  it "unknown_and_empty_events_are_skipped" do
    events = [CD.event("debug"), CD.event("future")]
    events += cohere_content("text", "ok").first(2)
    events << CD.event("content-delta", 0, JSON.parse(%({"content":{"thinking":"ignored"}})))
    events << CD.event("tool-plan-delta", message: JSON.parse("{}"))
    events << CD.event("content-end", 0)
    response = CD.decode(CD.stream(events), true)
    response.choice.size.should eq(1)
    response.choice.first.native_item.should eq(JSON.parse(%({"type":"text","text":"ok"})))
  end

  it "an_unknown_part_is_kept_whole" do
    events = [CD.event("content-start", 0, JSON.parse(%({"content":{"type":"future","text":"a","values":[1]}}))),
              CD.event("content-delta", 0, JSON.parse(%({"content":{"text":"b","values":[2]}}))), CD.event("content-end", 0)]
    response = CD.decode(CD.stream(events), true)
    response.choice.first.opaque.try(&.item).should eq(JSON.parse(%({"type":"future","text":"ab","values":[1,2]})))
  end

  it "incomplete_blocks_keep_no_item" do
    events = cohere_content("text", "  ") + cohere_call_events(arguments: "[1]")
    events += cohere_call_events(1, "c2", %({"q":)).first(2)
    response = CD.decode(CD.stream(events, "TOOL_CALL"), true)
    response.tool_calls.size.should eq(2)
    response.tool_calls.all?(&.native.nil?).should be_true
    response.tool_calls.map(&.function.invalid_arguments).should eq(["[1]", %({"q":)])
    response.stop.failure?.should be_true
  end

  it "a_reply_without_content_answers_nothing" do
    [JSON.parse("{}"), JSON.parse(%({"content":[],"tool_calls":[]}))].each do |message|
      response = CD.decode([CD.reply(message)])
      response.choice.should be_empty
      response.stop.kind.stop?.should be_true
    end
  end

  it "finish_reasons_map_to_rig_endings" do
    ["TIMEOUT", "ERROR"].each do |reason|
      response = CD.decode([CD.reply(reason: reason)])
      response.stop.failure?.should be_true
      response.finish_reason.try(&.to_wire).should eq(reason)
    end
    response = CD.decode([JSON.parse(%({"type":"message-end","delta":{"finish_reason":"ERROR","error":"overloaded"}}))], true)
    response.error.should eq("overloaded")
    response.raw["error"].as_s.should eq("overloaded")
  end

  it "citations_resolve_the_same_unary_and_streamed" do
    citation = JSON.parse(%({"type":"TEXT_CONTENT","start":0,"end":4,"text":"Café","sources":[{"type":"document","id":"d"}]}))
    message = JSON.parse({"content" => [{"type" => "text", "text" => "Café."}], "citations" => [citation]}.to_json)
    events = cohere_content("text", "Café.")
    events << CD.event("citation-start", 0, JSON::Any.new({"citations" => citation}))
    whole = CD.decode([CD.reply(message)])
    streamed = CD.decode(CD.stream(events), true)
    whole.choice.should eq(streamed.choice)
    whole.choice.first.text.try(&.citations.size).should eq(1)
  end

  it "the_cost_prices_the_billed_units" do
    usage = JSON.parse(%({"tokens":{"input_tokens":1706,"output_tokens":43,"reasoning_tokens":7},"billed_units":{"input_tokens":56,"output_tokens":20},"cached_tokens":112}))
    [false, true].each do |streamed|
      response = CD.decode([CD.reply(usage: usage)], streamed)
      response.usage.input_tokens.should eq(1706)
      cost = response.usage.cost.should_not be_nil
      cost.input.should eq(56.0 * 2.5 / 1e6)
      cost.output.should eq(20.0 * 10.0 / 1e6)
    end
    response = CD.decode([CD.reply])
    response.usage.cost.try(&.input).should eq(10.0 * 2.5 / 1e6)
  end

  it "a_streamed_reply_without_a_plan_rebuilds_no_tool_plan" do
    response = CD.decode(CD.stream(cohere_content("text", "ok")), true)
    response.raw["message"].as_h.has_key?("tool_plan").should be_false
    CD::W::CohereExtras.from_reply("cohere.chat", response.raw).tool_plan.should be_nil
  end
end
