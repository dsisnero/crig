require "../../../../spec_helper"
private alias RNS = ResponsesNativeHistory

# Exact event assertions from pinned responses_api/streaming/tests.rs.
describe "Responses native call streaming" do
  it "streams interleaved argument deltas before their done items" do
    response, events = RNS.streamed_events([
      RNS.call_item(0, "add", ""), RNS.argument_delta(0, %({"x":)),
      RNS.call_item(1, "lookup", ""), RNS.argument_delta(1, %({"q":"ri)),
      RNS.argument_delta(0, "1}"), RNS.argument_delta(1, %(g"})),
      RNS.call_item(0, "add", %({"x":1}), true),
      RNS.call_item(1, "lookup", %({"q":"rig"}), true), RNS.terminal,
    ])
    response.choice.compact_map(&.tool_call).size.should eq(2)
    RNS.call_events(events).should eq([
      "0:start:add", %(0:args:{"x":), "1:start:lookup", %(1:args:{"q":"ri),
      "0:args:1}", %(1:args:g"}), %(0:end:{"x":1}), %(1:end:{"q":"rig"}),
    ])
  end

  it "sends only the remainder of an extension and restates contradictory arguments" do
    { %({"x":1}) => ["0:start:add", %(0:args:{"x":), "0:args:1}", %(0:end:{"x":1})],
     %({"y":2}) => ["0:start:add", %(0:args:{"x":), %(0:end:{"y":2})] }.each do |arguments, expected|
      _response, events = RNS.streamed_events([
        RNS.call_item(0, "add", ""), RNS.argument_delta(0, %({"x":)),
        RNS.call_item(0, "add", arguments, true), RNS.terminal,
      ])
      RNS.call_events(events).should eq(expected)
    end
  end

  it "streams escaped custom input as the object its call ends with" do
    events = JSON.parse(%([
      {"type":"response.output_item.added","output_index":0,"item":{"type":"custom_tool_call","id":"ctc_1","call_id":"call_1","name":"shell","input":""}},
      {"type":"response.custom_tool_call_input.delta","output_index":0,"delta":"echo \\"hi"},
      {"type":"response.custom_tool_call_input.delta","output_index":0,"delta":"\\"\\nls"},
      {"type":"response.output_item.done","output_index":0,"item":{"type":"custom_tool_call","id":"ctc_1","call_id":"call_1","name":"shell","input":"echo \\"hi\\"\\nls","status":"completed"}},
      #{RNS.terminal.to_json}
    ])).as_a
    response, delivered = RNS.streamed_events(events)
    fragments = delivered.select(&.event.arguments?).compact_map(&.json)
    fragments.size.should be >= 2
    JSON.parse(fragments.join).should eq(JSON.parse({"input" => "echo \"hi\"\nls"}.to_json))
    call = response.choice.first.tool_call || raise "call"
    call.function.arguments_value.should eq(JSON.parse(fragments.join))
    response.choice.first.native_item.should eq(events[3]["item"])
  end

  it "streams added arguments immediately and emits nothing for an empty delta" do
    _response, events = RNS.streamed_events([
      RNS.call_item(0, "add", %({"x":)), RNS.argument_delta(0, ""),
      RNS.argument_delta(0, "1}"), RNS.call_item(0, "add", %({"x":1}), true), RNS.terminal,
    ])
    RNS.call_events(events).should eq(["0:start:add", %(0:args:{"x":), "0:args:1}", %(0:end:{"x":1})])
  end
end
