require "../../../../../spec_helper"

private alias CNHard = ChatNativeHistory

private def cn_hard_wire
  CNHard.wire(Crig::Providers::OpenAI::Wire::Dialects::OPENROUTER, "gpt-4.1-nano")
end

private def cn_signature(value : String)
  CNHard.chunk(JSON.parse({"reasoning_details" => [{"type" => "reasoning.text", "text" => "", "signature" => value, "index" => 0}]}.to_json))
end

describe "Chat native hard cases (pinned hard_case_tests.rs)" do
  it "joins a late signature to reasoning before the answer and replays it" do
    wire = cn_hard_wire
    response = CNHard.decode(wire, [CNHard.chunk(JSON.parse(%q({"reasoning":"thinking"}))), CNHard.chunk(JSON.parse(%q({"content":"answer"}))), cn_signature("sig-late"), CNHard.chunk(JSON.parse("{}"), "stop"), "[DONE]"], true)
    response.choice.map(&.kind.to_s).should eq(%w[Reasoning Text])
    response.choice[0].reasoning.try(&.text).should eq("thinking")
    response.choice[1].text.try(&.text).should eq("answer")
    expected = JSON.parse(%q([{"type":"reasoning.text","text":"","signature":"sig-late","index":0}]))
    response.choice[0].native_item.try(&.["reasoning_details"]).should eq(expected)
    sent = CNHard.sent(wire, [Crig::Completion::Message.user("q"), CNHard.turn(response)])["messages"][1]
    sent["reasoning"].should eq("thinking")
    sent["reasoning_details"].should eq(expected)
  end

  it "stores late reasoning first while streaming starts in arrival order" do
    response, events = CNHard.events(cn_hard_wire, [CNHard.chunk(JSON.parse(%q({"content":"answer"}))), CNHard.chunk(JSON.parse(%q({"reasoning":"late"}))), CNHard.chunk(JSON.parse("{}"), "stop"), "[DONE]"])
    response.choice.map(&.canonical).should eq([Crig::Completion::AssistantContent.reasoning("late"), Crig::Completion::AssistantContent.text("answer")])
    events.select(&.event.start?).map(&.part_kind).should eq([Crig::Streaming::PartKind::Text, Crig::Streaming::PartKind::Reasoning])
  end

  it "keeps the first signature for a detail signed a second time" do
    response = CNHard.decode(cn_hard_wire, [CNHard.chunk(JSON.parse(%q({"reasoning":"thinking"}))), cn_signature("sig-1"), cn_signature("sig-2"), CNHard.chunk(JSON.parse(%q({"content":"answer"}))), CNHard.chunk(JSON.parse("{}"), "stop"), "[DONE]"], true)
    reasoning = response.choice.select(&.kind.reasoning?)
    reasoning.size.should eq(1)
    reasoning[0].native_item.try(&.["reasoning_details"]).should eq(JSON.parse(%q([{"type":"reasoning.text","text":"","signature":"sig-1","index":0}])))
  end

  it "renames a repeated provider id while preserving both calls" do
    frames = [0, 1].map do |index|
      CNHard.chunk(JSON.parse({"tool_calls" => [{"index" => index, "id" => "call_same", "type" => "function", "function" => {"name" => "add", "arguments" => {"a" => index + 1}.to_json}}]}.to_json))
    end
    response = CNHard.decode(CNHard.wire, frames + [CNHard.chunk(JSON.parse("{}"), "tool_calls"), "[DONE]"], true)
    calls = response.choice.compact_map(&.tool_call)
    calls.size.should eq(2)
    calls[0].id.wire.should eq("call_same")
    calls[0].id.local?.should be_false
    calls[1].id.local?.should be_true
    calls[1].id.should_not eq(calls[0].id)
  end
end
