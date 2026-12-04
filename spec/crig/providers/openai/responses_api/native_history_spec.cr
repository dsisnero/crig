require "../../../../spec_helper"
private alias RNH = ResponsesNativeHistory

describe "Responses native decode and replay (pinned history_tests.rs)" do
  it "keeps a done call's announced and streamed fields when its restatement omits them" do
    %w[arguments name call_id].each do |missing|
      events = RNH.streamed_call
      events[6]["item"].as_h.delete(missing)
      response, ended = RNH.decode(events)
      ended.should be_true
      calls = response.choice.compact_map(&.tool_call)
      calls.size.should eq(1)
      calls[0].id.wire.should eq("call_1")
      calls[0].function.name.should eq("f")
      calls[0].function.arguments_value.should eq(JSON.parse(%({"a":1})))
      input = RNH.input(response)
      call = input.find { |item| item["type"]?.try(&.as_s?) == "function_call" } || raise "call"
      output = input.find { |item| item["type"]?.try(&.as_s?) == "function_call_output" } || raise "output"
      call["id"].as_s.should eq("fc_1")
      call["call_id"].should eq(output["call_id"])
    end
  end

  it "strips cut replies' native items and backfills ciphertext only at the terminal" do
    events = RNH.streamed_call
    events[2]["item"].as_h.delete("encrypted_content")
    partial, ended = RNH.decode(events.first(7), true)
    ended.should be_false
    partial.choice.should_not be_empty
    [3, 5, 7].each do |cut|
      partial, _ended = RNH.decode(events.first(cut), true)
      partial.choice.all? { |block| block.native_item.nil? }.should be_true
    end
    events.last["response"].as_h["output"] = JSON::Any.new([RNH.reasoning])
    response, _ended = RNH.decode(events)
    response.choice.all? { |block| !block.native_item.nil? }.should be_true
    response.choice[0].native_item.try(&.["encrypted_content"].as_s).should eq("enc")
  end

  it "replays a cut call after a missing index canonically" do
    added = JSON.parse(RNH.call.to_json)
    added.as_h["arguments"] = JSON::Any.new("")
    added.as_h["status"] = JSON::Any.new("in_progress")
    events = JSON.parse(%([
      {"type":"response.created","response":{"id":"resp_1","status":"in_progress","output":[]}},
      {"type":"response.output_item.added","output_index":1,"item":#{added.to_json}},
      {"type":"response.function_call_arguments.done","output_index":1,"item_id":"fc_1","arguments":"{}"},
      {"type":"response.output_item.done","output_index":1,"item":#{RNH.call.to_json}}
    ])).as_a
    response, ended = RNH.decode(events, true)
    ended.should be_false
    response.choice.all? { |block| block.native_item.nil? }.should be_true
    input = RNH.input(response, rollback: true)
    input.any? { |item| item["type"]?.try(&.as_s?) == "function_call" && item["call_id"]?.try(&.as_s?) == "call_1" }.should be_true
    input.any? { |item| item["id"]?.try(&.as_s?) == "fc_1" }.should be_false
  end

  it "omits unresolved stateless reasoning and its following call's item identity" do
    response = RNH.whole(JSON::Any.new([RNH.reasoning(cipher: nil), RNH.call]))
    input = RNH.input(response, params: JSON.parse(%({"store":false})))
    input.any? { |item| item["type"]?.try(&.as_s?) == "reasoning" }.should be_false
    call = input.find { |item| item["type"]?.try(&.as_s?) == "function_call" } || raise "call"
    call["id"]?.should be_nil
    call["call_id"].as_s.should eq("call_1")
    stored = RNH.input(response)
    stored[1]["id"].as_s.should eq("rs_1")
    stored[2]["id"].as_s.should eq("fc_1")
  end

  it "keeps a result's native call kind when a custom tool with its name is now declared" do
    response = RNH.whole(JSON::Any.new([RNH.call]))
    custom = Crig::Providers::OpenAI::ResponsesToolDefinition.from_json(%({"type":"custom","name":"f"}))
    input = RNH.input(response, wire: RNH.wire.with_tool(custom))
    input.map { |item| item["type"].as_s }.should eq(%w[message function_call function_call_output])
  end

  it "restates a terminal shifted against the streamed indices without repeating text" do
    events = JSON.parse(%([
      {"type":"response.output_text.delta","output_index":1,"content_index":0,"delta":"hi"},
      {"type":"response.completed","response":{"id":"r","status":"completed","model":"gpt-5.4","output":[#{RNH.message.to_json}]}}
    ])).as_a
    response, _ended = RNH.decode(events)
    response.choice.compact_map(&.text).map(&.text).join.should eq("hi")
    response.choice[0].native_item.should eq(RNH.message)
  end

  it "places a terminal-only hosted item between the streamed items as in unary" do
    search = JSON.parse(%({"type":"web_search_call","id":"ws_1","status":"completed","action":{"type":"search","query":"q"}}))
    output = JSON::Any.new([RNH.reasoning, search, RNH.message])
    events = JSON.parse(%([
      {"type":"response.output_item.done","output_index":0,"item":#{RNH.reasoning.to_json}},
      {"type":"response.output_item.done","output_index":2,"item":#{RNH.message.to_json}},
      {"type":"response.completed","response":{"id":"r","status":"completed","model":"gpt-5.4","output":#{output.to_json}}}
    ])).as_a
    streamed, _ended = RNH.decode(events)
    whole = RNH.whole(output)
    streamed.choice.map(&.kind).should eq(whole.choice.map(&.kind))
    whole.choice.map(&.kind.to_s).should eq(%w[Reasoning Opaque Text])
  end

  it "folds raw reasoning under a summary as the whole reply does" do
    reasoning = JSON.parse(%({"type":"reasoning","id":"rs_1","summary":[{"type":"summary_text","text":"sum"}],"content":[{"type":"reasoning_text","text":"raw"}],"encrypted_content":"enc"}))
    output = JSON::Any.new([reasoning, RNH.message])
    events = JSON.parse(%([
      {"type":"response.output_item.added","output_index":0,"item":{"type":"reasoning","id":"rs_1","summary":[]}},
      {"type":"response.reasoning_text.delta","output_index":0,"item_id":"rs_1","content_index":0,"delta":"raw"},
      {"type":"response.reasoning_summary_text.delta","output_index":0,"item_id":"rs_1","summary_index":0,"delta":"sum"},
      {"type":"response.output_item.done","output_index":0,"item":#{reasoning.to_json}},
      {"type":"response.output_item.added","output_index":1,"item":{"type":"message","id":"msg_1","role":"assistant","content":[]}},
      {"type":"response.output_text.delta","output_index":1,"item_id":"msg_1","content_index":0,"delta":"hi"},
      {"type":"response.output_item.done","output_index":1,"item":#{RNH.message.to_json}},
      {"type":"response.completed","response":#{RNH.body(output).to_json}}
    ])).as_a
    streamed, _ended = RNH.decode(events)
    streamed.choice.should eq(RNH.whole(output).choice)
  end

  it "does not replay reasoning before a call dropped for having no name" do
    nameless = JSON.parse(RNH.call.to_json)
    nameless.as_h.delete("name")
    response = RNH.whole(JSON::Any.new([RNH.reasoning, nameless, RNH.message]))
    input = RNH.input(response)
    input.any? { |item| item["id"]?.try(&.as_s?) == "rs_1" }.should be_false
    input.any? { |item| item["type"]?.try(&.as_s?) == "message" && item["role"]?.try(&.as_s?) == "assistant" }.should be_true
  end
end
