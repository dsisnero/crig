require "../../spec_helper"

private alias Cite = Crig::Completion::Citation
private alias CSource = Crig::Completion::Source
private alias Location = Crig::Completion::SourceLocation
private alias CText = Crig::Completion::Text
private alias WSpan = Crig::Wire::WireSpan
private alias WUnit = Crig::Wire::SpanUnit
private alias WCite = Crig::Wire::WireCitation

private def citation_source
  CSource.new(Location.url("https://a.example"))
end

private def resolved_citations(spans : Array(WSpan))
  CText.new("é 𝄞 Dock Seven").attach_citations([] of Cite, spans.map { |span| WCite.new(span, [citation_source]) })
end

describe "canonical citations (v0.44 message/citation/tests.rs)" do
  it "resolves every offset unit to the same byte span" do
    spans = [WSpan.new(8, 18, WUnit::Bytes), WSpan.new(4, 14, WUnit::Chars), WSpan.new(5, 15, WUnit::Utf16)]
    text = resolved_citations(spans.map(&.quoted("Dock Seven")))
    text.citations.size.should eq(3)
    text.citations.each do |citation|
      citation.span.try(&.range).should eq(8_u64...18_u64)
      text.cited(citation).should eq("Dock Seven")
    end
  end

  it "rejects splits, overruns, reversed ranges and overflowing offsets" do
    spans = [WSpan.new(1, 3, WUnit::Bytes), WSpan.new(3, 4, WUnit::Utf16), WSpan.new(0, 99, WUnit::Chars), WSpan.new(0, 99, WUnit::Utf16), WSpan.new(4, 2, WUnit::Chars), WSpan.new(0_u64, UInt64::MAX, WUnit::Bytes)]
    resolved_citations(spans).citations.should be_empty
  end

  it "requires the resolved span to match the quote" do
    resolved_citations([WSpan.new(4, 14, WUnit::Bytes).quoted("Dock Seven")]).citations.should be_empty
  end

  it "keeps whole blocks and resolved spans while dropping incorrect quotes" do
    wire = [WCite.new(nil, [citation_source]), WCite.new(WSpan.new(4, 14, WUnit::Chars).quoted("Dock Seven"), [citation_source]), WCite.new(WSpan.new(4, 14, WUnit::Chars).quoted("Dock Eight"), [citation_source])]
    text = CText.new("é 𝄞 Dock Seven").attach_citations([] of Cite, wire)
    text.citations.map { |citation| text.cited(citation) }.should eq(["é 𝄞 Dock Seven", "Dock Seven"])
  end

  it "hides citations after edits and restores them when the text is restored" do
    text = CText.new("Dock Seven").with_citations([Cite.new([citation_source])])
    text.citations.size.should eq(1)
    text.text += "!"
    text.citations.should be_empty
    text.text = "Dock Seven"
    text.citations.size.should eq(1)
    text.clear_citations
    text.citations.should be_empty
  end

  it "makes spans only on byte boundaries and rejects another text's overrun" do
    text = CText.new("é 𝄞 Dock Seven")
    text.span(0...2).should_not be_nil
    [0...1, 2...0, 0...99].each { |range| text.span(range).should be_nil }
    citation = Cite.new([citation_source])
    citation.span = CText.new("a longer text than the first").span(20...28)
    CText.new("short").with_citations([citation]).citations.should be_empty
  end

  it "excludes citations from native replay fingerprints" do
    plain = Crig::Completion::AssistantContent.text("Dock Seven")
    text = CText.new("Dock Seven").with_citations([Cite.new([citation_source])])
    cited = Crig::Completion::AssistantContent.new(Crig::Completion::AssistantContent::Kind::Text, text: text)
    cited.fingerprint.should eq(plain.fingerprint)
    cited.canonical.text.try(&.citations.size).should eq(1)
  end

  it "keeps uncited text serialization unchanged" do
    plain = Crig::Completion::AssistantContent.text("hi")
    JSON.parse(plain.to_json).should eq(JSON.parse(%({"type":"text","text":"hi"})))
  end

  it "round trips citations and drops malformed lists and stored overruns" do
    text = CText.new("Dock Seven")
    citation = Cite.new([citation_source.title("Docks")])
    citation.span = text.span(0...4)
    text = text.with_citations([citation])
    stored = JSON.parse(text.to_json)
    CText.from_json(stored.to_json).should eq(text)
    stored["citations"].as_h["list"] = JSON::Any.new("not a list")
    CText.from_json(stored.to_json).citations.should be_empty
    stored = JSON.parse(text.to_json)
    stored["citations"]["list"][0].as_h["span"] = JSON.parse(%({"start":0,"end":99}))
    CText.from_json(stored.to_json).citations.should be_empty
    stored = JSON.parse(text.to_json)
    stored.as_h["text"] = JSON::Any.new("Dock Eight")
    CText.from_json(stored.to_json).citations.should be_empty
  end

  it "round trips every source location and document range without changing units" do
    locations = [Location.url("https://rig.rs"), Location.file("f", "notes", "container"), Location.tool_output("tool"), Location.search_result(2_u32, "source", 1_u32...3_u32)]
    [Crig::Completion::DocumentRange.chars(1_u64...9_u64), Crig::Completion::DocumentRange.pages(1_u32...3_u32), Crig::Completion::DocumentRange.blocks(0_u32...2_u32)].each do |within|
      locations << Location.document(1_u32, "doc", within)
    end
    locations.each do |location|
      source = CSource.new(location).title("title").cited_text("quote").confidence(0.5_f32)
      CSource.from_json(source.to_json).should eq(source)
    end
  end

  it "preserves full-width source offsets and accepts null optional location fields" do
    location = Location.document(nil, nil, Crig::Completion::DocumentRange.chars(0_u64...UInt64::MAX))
    text = CText.new("answer").with_citations([Cite.new([CSource.new(location)])])
    CText.from_json(text.to_json).should eq(text)
    Location.from_json(%({"type":"document","index":null,"id":null,"within":null})).should eq(Location.document)
    Location.from_json(%({"type":"url","url":"ok","index":"ignored"})).should eq(Location.url("ok"))
  end

  it "drops unreadable stored sources without failing text deserialization" do
    text = CText.new("answer").with_citations([Cite.new([citation_source])])
    [JSON.parse(%({"type":"future"})), JSON.parse(%({"type":"file"})), JSON.parse(%({"type":"url","url":7}))].each do |location|
      stored = JSON.parse(text.to_json)
      stored["citations"]["list"][0]["sources"][0].as_h["location"] = location
      loaded = CText.from_json(stored.to_json)
      loaded.text.should eq("answer")
      loaded.citations.should be_empty
    end
  end

  it "preserves citations through tagged assistant, user and tool-result history" do
    text = CText.new("answer").with_citations([Cite.new([citation_source])])
    assistant = Crig::Completion::AssistantContent.new(Crig::Completion::AssistantContent::Kind::Text, text: text)
    user = Crig::Completion::UserContent.new(Crig::Completion::UserContent::Kind::Text, text: text)
    result = Crig::Completion::ToolResultContent.new(Crig::Completion::ToolResultContent::Kind::Text, text: text)
    Crig::Completion::AssistantContent.from_json(assistant.to_json).text.should eq(text)
    Crig::Completion::UserContent.from_json(user.to_json).text.should eq(text)
    Crig::Completion::ToolResultContent.from_json(result.to_json).text.should eq(text)
    message = Crig::Completion::Message.assistant(Crig::Completion::AssistantMessage.new([assistant]))
    Crig::Completion::Message.from_json(message.to_json).should eq(message)
  end
end
