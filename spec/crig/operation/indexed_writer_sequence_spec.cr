require "../../spec_helper"
require "../../support/indexed_writer_sequences"

private alias IWS = IndexedWriterSequences
private alias ISB = IWS::Block

# Exact event arrays from the pinned operation/completion/tests.rs.
describe "original indexed-writer event sequences" do
  it "a_named_call_starts_when_it_opens_and_streams_each_fragment" do
    events, _ = IWS.write do |writer|
      writer.open(0_u64, ISB.call(Crig::Completion::CallId.from_wire("call_1"), "lookup"), JSON::Any.new(nil))
      writer.push(0_u64, %({"city":))
      writer.open(1_u64, ISB.text, JSON::Any.new(nil))
      writer.push(1_u64, "checking")
      writer.push(0_u64, %("Paris"}))
      writer.finish(0_u64)
      writer.finish(1_u64)
    end
    IWS.shape(events).should eq(["0:start:lookup", %(0:args:{"city":), "1:start:", "1:text:checking", %(0:args:"Paris"}), "0:end", "1:end"])
    streamed, ended = IWS.streamed_and_final(events, 0)
    JSON.parse(streamed).should eq(ended)
  end

  it "fragments_before_the_name_wait_for_it_then_stream" do
    events, _ = IWS.write do |writer|
      writer.fragment(0_u64, IWS.fragment("call_1", arguments: %({"x":)))
      writer.fragment(0_u64, IWS.fragment("call_1", "add"))
      writer.fragment(0_u64, IWS.fragment("call_1", arguments: "1,"))
      writer.fragment(0_u64, IWS.fragment("call_1", arguments: %("y":2})))
    end
    IWS.shape(events).should eq(["0:start:add", %(0:args:{"x":), "0:args:1,", %(0:args:"y":2}), "0:end"])
    streamed, ended = IWS.streamed_and_final(events, 0)
    streamed.should eq(%({"x":1,"y":2}))
    ended.should eq(JSON.parse(%({"x":1,"y":2})))
  end

  it "parallel_calls_interleave_under_their_own_parts" do
    events, _ = IWS.write do |writer|
      writer.fragment(0_u64, IWS.fragment("a", "add", %({"x":)))
      writer.fragment(1_u64, IWS.fragment("b", "weather", %({"city":)))
      writer.fragment(0_u64, IWS.fragment("a", "add", "1}"))
      writer.fragment(1_u64, IWS.fragment("b", "weather", %("Rome"})))
    end
    IWS.shape(events).should eq(["0:start:add", %(0:args:{"x":), "1:start:weather", %(1:args:{"city":), "0:args:1}", %(1:args:"Rome"}), "0:end", "1:end"])
    [JSON.parse(%({"x":1})), JSON.parse(%({"city":"Rome"}))].each_with_index do |arguments, part|
      streamed, ended = IWS.streamed_and_final(events, part)
      ended.should eq(arguments)
      JSON.parse(streamed).should eq(arguments)
    end
  end

  it "a_call_sent_whole_starts_streams_once_and_ends" do
    events, _ = IWS.write do |writer|
      writer.whole(0_u64, ISB.call(Crig::Completion::CallId.from_wire("call_1"), "add"), JSON::Any.new(nil), %({"x":1}))
      writer.open(1_u64, ISB.call(Crig::Completion::CallId.from_wire("call_2"), "noop"), JSON::Any.new(nil))
      writer.finish(1_u64)
    end
    IWS.shape(events).should eq(["0:start:add", %(0:args:{"x":1}), "0:end", "1:start:noop", "1:args:{}", "1:end"])
  end

  it "a_call_that_never_names_a_tool_streams_nothing" do
    events, _ = IWS.write do |writer|
      writer.fragment(0_u64, IWS.fragment("call_1", arguments: %({"x":1})))
      writer.open(1_u64, ISB.text, JSON::Any.new(nil))
      writer.push(1_u64, "done")
      writer.finish(1_u64)
    end
    IWS.shape(events).should eq(["1:start:", "1:text:done", "1:end"])
  end

  it "a_placeholder_null_waits_for_the_real_arguments" do
    events, _ = IWS.write do |writer|
      ["null", %({"x":), "1}"].each do |arguments|
        writer.fragment(0_u64, IWS.fragment("call_1", "add", arguments))
      end
    end
    IWS.shape(events).should eq(["0:start:add", %(0:args:{"x":), "0:args:1}", "0:end"])
    streamed, ended = IWS.streamed_and_final(events, 0)
    streamed.should eq(%({"x":1}))
    ended.should eq(JSON.parse(%({"x":1})))
  end

  it "a_placeholder_null_never_replaced_streams_the_ended_arguments" do
    events, _ = IWS.write do |writer|
      writer.fragment(0_u64, IWS.fragment("call_1", "noop", "null"))
    end
    IWS.shape(events).should eq(["0:start:noop", "0:args:{}", "0:end"])
    streamed, ended = IWS.streamed_and_final(events, 0)
    JSON.parse(streamed).should eq(ended)
  end

  it "a_started_call_keeps_the_name_its_start_stated" do
    events, _ = IWS.write do |writer|
      writer.fragment(0_u64, IWS.fragment("call_1", "add", %({"x":1,)))
      writer.fragment(0_u64, IWS.fragment("call_1", "multiply", %("y":2})))
    end
    IWS.shape(events).should eq(["0:start:add", %(0:args:{"x":1,), %(0:args:"y":2}), "0:end"])
    ending = events.find(&.event.end?).should_not be_nil
    ending.content.try(&.tool_call).try(&.function.name).should eq("add")
  end

  it "a_restated_call_starts_with_its_name" do
    call = Crig::Completion::AssistantContent.tool_call("call_1", "add", JSON.parse(%({"x":1})))
    response = Crig::Completion::CompletionResponse(JSON::Any).new(
      choice: [call], usage: Crig::Completion::Usage.new,
      origin: Crig::Completion::Origin.new("test", "test", "test"), raw_response: JSON::Any.new(nil),
    )
    items = Crig::Operation::Completion.events_of(response).to_a
    events = Crig::Streaming::Transcript.from_items(items).events
    IWS.shape(events).should eq(["0:start:add", %(0:args:{"x":1}), "0:end"])
  end
end
