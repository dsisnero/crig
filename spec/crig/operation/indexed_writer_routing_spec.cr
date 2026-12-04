require "../../spec_helper"
require "../../support/indexed_writer_sequences"

private alias IWR = IndexedWriterSequences
private alias IRB = IWR::Block

describe "original indexed-writer ordering, routing and failure" do
  it "blocks_keep_the_order_their_items_opened_in" do
    _, response = IWR.write do |writer|
      writer.open(0_u64, IRB.reasoning, JSON::Any.new(nil))
      writer.open(1_u64, IRB.text, JSON::Any.new(nil))
      writer.open(2_u64, IRB.call(Crig::Completion::CallId.from_wire("call_1"), "lookup"), JSON::Any.new(nil))
      writer.push(2_u64, "{}")
      writer.finish(2_u64)
      writer.push(1_u64, "answer")
      writer.finish(1_u64)
      writer.push(0_u64, "think")
      writer.finish(0_u64)
    end
    response.choice.map(&.kind.to_s).should eq(%w[Reasoning Text ToolCall])
  end

  it "a_boundaryless_run_continues_while_the_kind_stays_the_same" do
    _, response = IWR.write do |writer|
      writer.run(IRB.text, "a")
      writer.run(IRB.text, "b")
      writer.run(IRB.reasoning, "r")
      writer.run(IRB.text, "c")
    end
    response.choice.should eq([
      Crig::Completion::AssistantContent.text("ab"),
      Crig::Completion::AssistantContent.reasoning("r"),
      Crig::Completion::AssistantContent.text("c"),
    ])
  end

  it "index_less_fragments_with_new_ids_are_new_calls" do
    _, response = IWR.write do |writer|
      writer.fragment(nil, IWR.fragment("a1", "weather", %({"city":)))
      writer.fragment(nil, IWR.fragment(arguments: %("Paris"})))
      writer.fragment(nil, IWR.fragment("b2", "weather", %({"city":"Rome"})))
      writer.fragment(0_u64, IWR.fragment("c3", "weather", %({"city":"Oslo"})))
      writer.fragment(0_u64, IWR.fragment("d4", "weather", %({"city":"Bern"})))
    end
    response.tool_calls.map { |call| {call.id.wire, call.function.arguments_value} }.should eq([
      {"a1", JSON.parse(%({"city":"Paris"}))},
      {"b2", JSON.parse(%({"city":"Rome"}))},
      {"c3", JSON.parse(%({"city":"Oslo"}))},
      {"d4", JSON.parse(%({"city":"Bern"}))},
    ])
  end

  it "index_less_id_less_fragments_open_a_call_once_the_last_is_whole" do
    _, response = IWR.write do |writer|
      [%({"q":"a"}), %({"q":), %("b"})].each do |arguments|
        writer.fragment(nil, IWR.fragment(name: "weather", arguments: arguments))
      end
    end
    response.tool_calls.map(&.function.arguments_value).should eq([JSON.parse(%({"q":"a"})), JSON.parse(%({"q":"b"}))])
  end

  it "an_empty_or_null_id_names_no_call" do
    ["", "null"].each do |stated|
      _, response = IWR.write do |writer|
        writer.fragment(0_u64, IWR.fragment(stated, "lookup", "{}"))
      end
      call = response.tool_calls.first
      call.id.local?.should be_true
      call.id.provider.should be_nil
    end
  end

  it "writing_to_an_item_that_is_not_open_is_an_error" do
    shared = IndexedWriterFixture.shared(wire: false, call_id_slot: nil)
    decoder = IndexedWriterDecoder.new { |writer| writer.push(9_u64, "orphan") }
    error = expect_raises(Crig::ProviderError, /not open/) do
      Crig::Driver.feed(decoder, shared, [0])
    end
    error.kind.response?.should be_true
    shared.end_value.should be_nil
  end

  it "a_reply_that_fails_mid_call_never_ends_the_call" do
    shared = IndexedWriterFixture.shared(wire: false, call_id_slot: nil)
    decoder = IndexedWriterDecoder.new do |writer|
      writer.fragment(0_u64, IWR.fragment("call_1", "add", %({"x":)))
      raise Crig::ProviderError.response("the connection dropped")
    end
    expect_raises(Crig::ProviderError, "the connection dropped") do
      Crig::Driver.feed(decoder, shared, [0])
    end
    events = IndexedWriterFixture.take(shared)
    IWR.validate(events)
    IWR.shape(events).should eq(["0:start:add", %(0:args:{"x":)])
    shared.end_value.should be_nil
  end
end
