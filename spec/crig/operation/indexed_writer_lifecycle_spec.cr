require "../../spec_helper"
require "../../support/indexed_writer_fixture"

private alias IWL = IndexedWriterFixture
private alias LC = Crig::Completion
private alias LB = Crig::Operation::Block

private def lifecycle_response(wire = false, slot : String? = nil, finish = Crig::Operation::Finish.new, &)
  shared = IWL.shared(wire: wire, call_id_slot: slot)
  writer = IWL::Writer.new(shared)
  yield writer, shared
  writer.end(finish)
  IWL.finish(shared)
end

# Exact native_lifecycle cells from the pinned operation/completion/tests.rs.
# Existing writer characterization lives beside these, on the same fixture.
describe "original indexed-writer native lifecycle parity" do
  it "merges deltas, concatenates signatures and preserves unknown native fields independently of canonical reasoning" do
    response = lifecycle_response do |writer, _shared|
      writer.open(7_u64, LB.reasoning, JSON.parse(%({"type":"thinking","thinking":"","signature":""})))
      deltas = JSON.parse(%([
        {"type":"thinking_delta","thinking":"hm"},
        {"type":"signature_delta","signature":"abc"},
        {"type":"signature_delta","signature":"def"},
        {"type":"novel_delta","novel":"x","list":[1]},
        {"type":"novel_delta","novel":"y","list":[2]}
      ])).as_a
      deltas.each do |delta|
        writer.edit(7_u64) { |item| Crig::Operation::Completion.merge(item, delta.as_h) }
      end
      writer.push(7_u64, "hm")
      writer.finish(7_u64)
    end
    response.choice.size.should eq(1)
    block = response.choice.first
    block.native_item.should eq(JSON.parse(%({"type":"thinking","thinking":"hm","signature":"abcdef","novel":"xy","list":[1,2]})))
    block.canonical.should eq(LC::AssistantContent.reasoning("hm"))
    block.canonical.native_item.should be_nil
  end

  it "keeps empty text only with a provider item and preserves empty redacted reasoning" do
    response = lifecycle_response do |writer, _shared|
      writer.open(0_u64, LB.text, JSON::Any.new(nil))
      writer.finish(0_u64)
      writer.open(1_u64, LB.text, JSON.parse(%({"thoughtSignature":"c2ln"})))
      writer.finish(1_u64)
      writer.open(2_u64, LB.reasoning(true), JSON::Any.new(nil))
      writer.finish(2_u64)
    end
    response.choice.size.should eq(2)
    text = response.choice[0].text.should_not be_nil
    text.text.should be_empty
    text.native.should_not be_nil
    response.choice[0].native_item.should eq(JSON.parse(%({"thoughtSignature":"c2ln"})))
    response.choice[1].reasoning.try(&.redacted?).should be_true
    response.choice[1].native_item.should be_nil
  end

  it "renames a reused provider call ID and removes only the duplicate's native item" do
    item = JSON.parse(%({"type":"function_call","call_id":"call_1"}))
    response = lifecycle_response do |writer, _shared|
      2.times do |index|
        writer.open(index.to_u64, LB.call(Crig::Completion::CallId.from_wire("call_1"), "lookup"), item)
        writer.push(index.to_u64, "{}")
        writer.finish(index.to_u64)
      end
    end
    calls = response.tool_calls
    calls.size.should eq(2)
    first, second = calls
    first.id.wire.should eq("call_1")
    first.id.local?.should be_false
    first.native.should_not be_nil
    first.native.try(&.item).should eq(item)
    second.id.local?.should be_true
    second.id.wire.should_not be_empty
    second.id.should_not eq(first.id)
    second.native.should be_nil
  end

  it "retains earlier native blocks and canonicalizes from the first item left unfinished at reply end" do
    [false, true].each do |consume_early|
      finish = Crig::Operation::Finish.new(reason: LC::FinishReason.from_wire("length"))
      response = lifecycle_response(wire: true, finish: finish) do |writer, shared|
        writer.whole(0_u64, LB.reasoning, JSON.parse(%({"sig":"a"})), "plan")
        writer.open(1_u64, LB.reasoning, JSON.parse(%({"sig":"b"})))
        writer.push(1_u64, "more")
        writer.whole(2_u64, LB.text, JSON.parse(%({"id":"msg_1"})), "answer")
        IWL.take(shared) if consume_early
      end
      response.choice.map { |block| !block.native_item.nil? }.should eq([true, false, false])
      response.choice.map(&.canonical).should eq([LC::AssistantContent.reasoning("plan"), LC::AssistantContent.reasoning("more"), LC::AssistantContent.text("answer")])
      response.choice[0].native_item.should eq(JSON.parse(%({"sig":"a"})))
      response.stop.kind.length?.should be_true
    end
  end

  it "keeps an id-less call's native item only when its wire declares a call ID slot" do
    item = JSON.parse(%({"functionCall":{"name":"lookup"}}))
    ["/functionCall/id", nil].each do |slot|
      finish = Crig::Operation::Finish.new(reason: LC::FinishReason.from_wire("tool_calls"))
      response = lifecycle_response(wire: true, slot: slot, finish: finish) do |writer, _shared|
        writer.fragment(0_u64, Crig::Operation::CallFragment.new(name: "lookup", arguments: "{}"))
        writer.edit(0_u64) { |_| item }
        writer.finish(0_u64)
      end
      response.choice.size.should eq(1)
      call = response.choice.first.tool_call.should_not be_nil
      call.id.local?.should be_true
      call.function.name.should eq("lookup")
      call.function.arguments.should eq(JSON.parse("{}"))
      response.choice.first.native_item.should eq(slot ? item : nil)
    end
  end
end
