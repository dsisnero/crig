require "../../spec_helper"
require "../../support/indexed_writer_sequences"

private alias WRB = Crig::Operation::Block

private def restatement_reply(&block : IndexedWriterFixture::Writer -> Nil)
  shared = IndexedWriterFixture.shared(wire: false, call_id_slot: nil)
  Crig::Driver.feed(IndexedWriterDecoder.new(&block), shared, [0])
  items = shared.items.to_a
  response = Crig::Driver.settle(shared, IndexedWriterFixture.reply)
  {items, response}
end

describe "original indexed writer restatement and independent read-back" do
  it "a_restated_response_streams_the_same_blocks" do
    _, response = restatement_reply do |writer|
      writer.open(0_u64, WRB.text, JSON.parse(%({"type":"text","text":""})))
      writer.edit(0_u64) { |item| Crig::Operation::Completion.merge(item, {"text" => JSON::Any.new("hi")}) }
      writer.push(0_u64, "hi")
      writer.finish(0_u64)
      writer.open(1_u64, WRB.opaque(false), JSON.parse(%({"type":"computer_call"})))
      writer.finish(1_u64)
    end
    items = Crig::Operation::Completion.events_of(response).to_a
    events = Crig::Streaming::Transcript.from_items(items).events
    events.select(&.event.end?).compact_map(&.content).should eq(response.choice)
    items.all?(&.kind.event?).should be_true
  end

  it "restating_an_opaque_item_keeps_it" do
    _, response = restatement_reply do |writer|
      writer.open(0_u64, WRB.opaque(true), JSON.parse(%({"type":"compaction","summary":"kept"})))
      writer.restate(0_u64, "ignored")
      writer.finish(0_u64)
    end
    response.choice.size.should eq(1)
    opaque = response.choice.first.opaque.should_not be_nil
    opaque.item["summary"].as_s.should eq("kept")
    opaque.replay?.should be_true
  end

  it "every_item_the_writer_emits_reads_back_on_its_own" do
    items, _ = restatement_reply do |writer|
      writer.open(0_u64, WRB.reasoning, JSON::Any.new(nil))
      writer.push(0_u64, "think")
      writer.finish(0_u64)
      writer.open(1_u64, WRB.text, JSON.parse(%({"type":"text","text":"hi"})))
      writer.push(1_u64, "hi")
      writer.unknown(Crig::Streaming::UnknownPayload.new(JSON.parse(%({"type":"web_search_call","id":"ws_1"}))))
      writer.open(2_u64, WRB.call(Crig::Completion::CallId.from_wire("call_1"), "write_file"), JSON.parse(%({"type":"function_call","call_id":"call_1"})))
      writer.push(2_u64, %({"path":"a.md",))
      writer.push(2_u64, %q("content":"line\n"}))
      writer.finish(2_u64)
      writer.finish(1_u64)
      writer.open(3_u64, WRB.opaque(true), JSON.parse(%({"type":"compaction"})))
      writer.finish(3_u64)
    end
    transcript = Crig::Streaming::Transcript.from_items(items)
    IndexedWriterSequences.shape(transcript.events).should eq([
      "0:start:", "0:reasoning:think", "0:end", "1:start:", "1:text:hi",
      "2:start:write_file", %(2:args:{"path":"a.md",), %q(2:args:"content":"line\n"}),
      "2:end", "1:end", "3:start:", "3:end",
    ])
    items.each do |item|
      Crig::Streaming::Item(Crig::Streaming::StreamEvent).from_json(item.to_json).should eq(item)
    end
    unknown = items.find(&.kind.unknown?).should_not be_nil
    unknown.unknown.try(&.value).should eq(JSON.parse(%({"type":"web_search_call","id":"ws_1"})))
    Crig::Streaming::Transcript.parse(JSON.parse(items.to_json)).should eq(transcript)
  end
end
