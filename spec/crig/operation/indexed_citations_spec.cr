require "../../spec_helper"

private alias CIOut = Crig::Wire::Out(Crig::Operation::Completion, Crig::Streaming::StreamEvent, Crig::Operation::Finish, Crig::Operation::Turn)
private alias CIShared = Crig::Wire::Shared(Crig::Operation::Completion, Crig::Streaming::StreamEvent, Crig::Operation::Finish, Crig::Operation::Turn)
private alias CIBlock = Crig::Operation::Block

private def ci_shared
  CIShared.new(Crig::Operation::Turn.new(Crig::Completion::Origin.new("openai.responses", "openai", "gpt-4o"), wire: true))
end

private def ci_take(shared : CIShared)
  events = [] of Crig::Streaming::StreamEvent
  while item = shared.items.shift?
    event = item.event || raise "event"
    shared.fold.absorb(event)
    events << event
  end
  events
end

private def ci_whole(url : String = "https://a.example")
  Crig::Wire::WireCitation.new(nil, [Crig::Completion::Source.new(Crig::Completion::SourceLocation.url(url))])
end

describe "indexed citations (v0.44 operation/completion/tests.rs)" do
  it "resolves citations received before their text closes" do
    shared = ci_shared
    writer = CIOut.new(shared)
    writer.open(0_u64, CIBlock.text, JSON.parse(%({"type":"text","text":""})))
    writer.push(0_u64, "Le quai ")
    citation = ci_whole
    citation.span = Crig::Wire::WireSpan.new(8, 19, Crig::Wire::SpanUnit::Chars).quoted("numéro sept")
    writer.cite(0_u64, citation)
    writer.cite(0_u64, ci_whole("https://b.example"))
    writer.push(0_u64, "numéro sept est ouvert.")
    writer.finish(0_u64)
    ci_take(shared)
    block = shared.fold.snapshot[0]
    text = block.text || raise "text"
    text.citations.map { |value| text.cited(value) }.should eq(["numéro sept", "Le quai numéro sept est ouvert."])
    text.citations.map { |value| value.sources[0].location.url }.should eq(["https://a.example", "https://b.example"])
    block.native_item.should_not be_nil
  end

  it "drops unresolved and wrong-kind citations without failing the reply" do
    shared = ci_shared
    writer = CIOut.new(shared)
    writer.open(0_u64, CIBlock.text, JSON::Any.new(nil))
    writer.push(0_u64, "Dock Seven")
    [Crig::Wire::WireSpan.new(0, 99, Crig::Wire::SpanUnit::Bytes), Crig::Wire::WireSpan.new(0, 4, Crig::Wire::SpanUnit::Bytes).quoted("Pier")].each do |span|
      citation = ci_whole
      citation.span = span
      writer.cite(0_u64, citation)
    end
    writer.open(1_u64, CIBlock.reasoning, JSON::Any.new(nil))
    writer.push(1_u64, "think")
    writer.cite(1_u64, ci_whole)
    writer.cite(7_u64, ci_whole)
    writer.finish(1_u64)
    writer.cite(1_u64, ci_whole)
    writer.finish(0_u64)
    ci_take(shared)
    writer.cite(1_u64, ci_whole)
    shared.fold.snapshot.size.should eq(2)
    shared.fold.snapshot[0].text.try(&.citations).should eq([] of Crig::Completion::Citation)
  end

  it "backfills queued and consumed text and replaces a restated list" do
    shared = ci_shared
    writer = CIOut.new(shared)
    writer.whole(0_u64, CIBlock.text, JSON.parse(%({"id":"msg"})), "Dock Seven")
    citation = ci_whole
    citation.span = Crig::Wire::WireSpan.new(5, 10, Crig::Wire::SpanUnit::Utf16).quoted("Seven")
    writer.cite(0_u64, citation)
    ends = ci_take(shared).select(&.event.end?)
    ended = ends[0].content.try(&.text) || raise "text"
    ended.cited(ended.citations[0]).should eq("Seven")
    writer.cite(0_u64, ci_whole("https://b.example"))
    shared.fold.snapshot[0].text.try(&.citations.size).should eq(2)
    writer.set_citations(0_u64, [ci_whole("https://c.example")])
    text = shared.fold.snapshot[0].text || raise "text"
    text.citations.map { |value| value.sources[0].location.url }.should eq(["https://c.example"])
    shared.fold.snapshot[0].native_item.should eq(JSON.parse(%({"id":"msg"})))
    writer.set_citations(0_u64, [] of Crig::Wire::WireCitation)
    shared.fold.snapshot[0].text.try(&.citations).should eq([] of Crig::Completion::Citation)
  end

  it "replaces pending and queued lists against restated text and keeps partial citations" do
    shared = ci_shared
    writer = CIOut.new(shared)
    writer.open(4_u64, CIBlock.text, JSON::Any.new(nil))
    writer.cite(4_u64, ci_whole("old"))
    writer.set_citations(4_u64, [ci_whole("new")])
    writer.push(4_u64, "draft")
    writer.restate(4_u64, "final")
    writer.close(4_u64)
    writer.set_citations(4_u64, [ci_whole("queued")])
    ci_take(shared)
    text = shared.fold.snapshot[0].text || raise "text"
    text.cited(text.citations[0]).should eq("final")
    text.citations[0].sources[0].location.url.should eq("queued")
  end
end
