require "../../../../spec_helper"
require "../../../../support/gemini_native_history"

private alias GCH = GeminiNativeHistory
private ANSWER = "Spain won — 2–1. Nico Williams scored first. Oyarzabal won it."

private def gc_support(text : String, part = 0, offset = 0, indices = [0], scores = [0.75])
  start = (ANSWER.byte_index(text) || raise "quote") - offset
  JSON.parse({"segment" => {"partIndex" => part, "startIndex" => start, "endIndex" => start + text.bytesize, "text" => text}, "groundingChunkIndices" => indices, "confidenceScores" => scores}.to_json)
end

private def gc_metadata(supports = [gc_support("Nico Williams scored first."), gc_support("Oyarzabal won it.", indices: [0, 1], scores: [0.5, 0.25])])
  JSON.parse({"groundingMetadata" => {"groundingChunks" => [
    {"web" => {"uri" => "https://example.com/final", "title" => "example.com"}},
    {"web" => {"uri" => "https://example.org/report", "title" => "example.org"}},
  ], "groundingSupports" => supports}}.to_json)
end

private def gc_texts(response)
  response.choice.compact_map(&.text)
end

private def gc_cited(text)
  text.citations.map { |citation| {text.cited(citation), citation.sources} }
end

private def gc_assert_grounding(response)
  text = gc_texts(response).first
  citations = text.citations
  citations.size.should eq(2)
  text.cited(citations[0]).should eq("Nico Williams scored first.")
  text.cited(citations[1]).should eq("Oyarzabal won it.")
  citations[0].span.try(&.start).should eq(ANSWER.byte_index("Nico").try(&.to_u64))
  citations[0].sources[0].should eq(Crig::Completion::Source.new(Crig::Completion::SourceLocation.url("https://example.com/final")).title("example.com").confidence(0.75_f32))
  citations[1].sources.map(&.confidence).should eq([0.5_f32, 0.25_f32])
end

describe "GenerateContent indexed grounding and recitation citations" do
  it "resolves unary grounding spans in bytes past multibyte characters" do
    response = GCH.decode([GCH.chunk([JSON.parse({"text" => ANSWER}.to_json)], "STOP", gc_metadata)])
    gc_assert_grounding(response)
    [JSON.parse(%({"partIndex":"0","startIndex":" 0 ","endIndex":"9"})), JSON.parse(%({"partIndex":0.0,"startIndex":0.0,"endIndex":9.0}))].each do |segment|
      metadata = gc_metadata
      metadata["groundingMetadata"].as_h["groundingSupports"] = JSON.parse({"supports" => [{"segment" => segment, "groundingChunkIndices" => [0]}]}.to_json)["supports"]
      response = GCH.decode([GCH.chunk([JSON.parse({"text" => ANSWER}.to_json)], "STOP", metadata)])
      text = gc_texts(response).first
      text.cited(text.citations.first).should eq("Spain won")
    end
  end

  it "counts a later part's segment from that part within the shared text run" do
    split = ANSWER.byte_index("Nico") || raise "split"
    parts = [JSON.parse({"text" => ANSWER.byte_slice(0, split)}.to_json), JSON.parse({"text" => ANSWER.byte_slice(split)}.to_json)]
    metadata = gc_metadata([gc_support("Nico Williams scored first.", 1, split), gc_support("Oyarzabal won it.", 1, split, [0, 1], [0.5, 0.25])])
    response = GCH.decode([GCH.chunk(parts, "STOP", metadata)])
    gc_texts(response).size.should eq(1)
    gc_assert_grounding(response)
  end

  it "gives streamed and unary answers the same canonical citations and native parts" do
    split = ANSWER.byte_index("Nico") || raise "split"
    whole = GCH.decode([GCH.chunk([JSON.parse({"text" => ANSWER}.to_json)], "STOP", gc_metadata)])
    frames = [GCH.chunk([JSON.parse({"text" => ANSWER.byte_slice(0, split)}.to_json)]), GCH.chunk([JSON.parse({"text" => ANSWER.byte_slice(split, 10)}.to_json)]), GCH.chunk([JSON.parse({"text" => ANSWER.byte_slice(split + 10)}.to_json)], "STOP", gc_metadata)]
    streamed = GCH.decode(frames, true)
    gc_assert_grounding(streamed)
    streamed.choice.should eq(whole.choice)
    streamed.raw.should eq(whole.raw)
  end

  it "uses whole-answer bytes for an unquoted streamed segment" do
    metadata = gc_metadata([gc_support("Spain won")])
    metadata["groundingMetadata"]["groundingSupports"][0]["segment"].as_h.delete("text")
    split = ANSWER.byte_index("Nico") || raise "split"
    response = GCH.decode([GCH.chunk([JSON.parse({"text" => ANSWER.byte_slice(0, split)}.to_json)]), GCH.chunk([JSON.parse({"text" => ANSWER.byte_slice(split)}.to_json)], "STOP", metadata)], true)
    text = gc_texts(response).first
    text.cited(text.citations.first).should eq("Spain won")
  end

  it "names retrieved documents and map sources and skips unknown or absent chunks" do
    metadata = JSON.parse({"groundingMetadata" => {
      "groundingChunks" => [
        {"retrievedContext" => {"documentName" => "corpora/c/documents/d", "title" => "Report", "text" => "Williams scored in the 47th minute."}},
        {"maps" => {"uri" => "https://maps.example/p", "title" => "Olympiastadion"}},
        {"unknown" => {"uri" => "https://ignored"}},
      ], "groundingSupports" => [gc_support("Nico Williams scored first.", indices: [0, 1, 2, 9], scores: [] of Float64)],
    }}.to_json)
    response = GCH.decode([GCH.chunk([JSON.parse({"text" => ANSWER}.to_json)], "STOP", metadata)])
    sources = gc_texts(response).first.citations.first.sources
    sources.should eq([
      Crig::Completion::Source.new(Crig::Completion::SourceLocation.document(id: "corpora/c/documents/d")).title("Report").cited_text("Williams scored in the 47th minute."),
      Crig::Completion::Source.new(Crig::Completion::SourceLocation.url("https://maps.example/p")).title("Olympiastadion"),
    ])
  end

  it "drops unsupported quotes and sources without losing the answer" do
    wrong = gc_support("Oyarzabal won it.")
    wrong["segment"].as_h["text"] = JSON::Any.new("Morata won it.")
    response = GCH.decode([GCH.chunk([JSON.parse({"text" => ANSWER}.to_json)], "STOP", gc_metadata([wrong, gc_support("Nico Williams scored first.", indices: [] of Int32)]))])
    gc_texts(response).first.citations.should be_empty
    gc_texts(response).first.text.should eq(ANSWER)
  end

  it "excludes thought text from answer placement" do
    parts = [JSON.parse(%({"text":"Spain won, I recall.","thought":true})), JSON.parse({"text" => ANSWER}.to_json)]
    metadata = gc_metadata([gc_support("Nico Williams scored first.", 1), gc_support("Oyarzabal won it.", 1, 0, [0, 1], [0.5, 0.25])])
    response = GCH.decode([GCH.chunk(parts, "STOP", metadata)])
    response.choice.first.reasoning.try(&.text).should eq("Spain won, I recall.")
    gc_assert_grounding(response)
  end

  it "projects recitations across call-separated text and Vertex whole-block sources" do
    split = ANSWER.byte_index("Nico") || raise "split"
    quote = "Oyarzabal won it."
    start = ANSWER.byte_index(quote) || raise "start"
    parts = [JSON.parse({"text" => ANSWER.byte_slice(0, split)}.to_json), JSON.parse(%({"functionCall":{"name":"lookup","args":{}}})), JSON.parse({"text" => ANSWER.byte_slice(split)}.to_json)]
    metadata = JSON.parse({"citationMetadata" => {
      "citationSources" => [{"startIndex" => start, "endIndex" => start + quote.bytesize, "uri" => "https://example.com/final", "license" => "mit"}],
      "citations"       => [{"startIndex" => 3, "endIndex" => 9, "uri" => "https://example.org/report", "title" => "Report"}],
    }}.to_json)
    response = GCH.decode([GCH.chunk(parts, "STOP", metadata)])
    head, tail = gc_texts(response)
    head.citations[0].span.should be_nil
    head.citations[0].sources[0].title.should eq("Report")
    tail.cited(tail.citations.first).should eq(quote)
    tail.citations.first.sources.first.location.url.should eq("https://example.com/final")
  end

  it "replays cited native parts exactly as the uncited reply" do
    parts = [JSON.parse({"text" => ANSWER, "thoughtSignature" => "c2ln"}.to_json)]
    cited = GCH.decode([GCH.chunk(parts, "STOP", gc_metadata)])
    plain = GCH.decode([GCH.chunk(parts, "STOP")])
    gc_texts(cited).first.citations.size.should eq(2)
    GCH.replayed(cited).should eq(GCH.replayed(plain))
    GCH.replayed(cited)["contents"][1]["parts"].should eq(JSON::Any.new(parts))
  end

  it "drops reversed and unresolvable ranges without overflowing" do
    [{"startIndex" => 10_i64, "endIndex" => 5_i64}, {"startIndex" => Int64::MAX - 1, "endIndex" => Int64::MAX}, {"startIndex" => 3_i64, "endIndex" => Int64::MAX}].each do |range|
      metadata = JSON.parse({"groundingMetadata" => {"groundingChunks" => [{"web" => {"uri" => "https://example.com"}}], "groundingSupports" => [{"segment" => range, "groundingChunkIndices" => [0]}]}}.to_json)
      [false, true].each do |streamed|
        response = GCH.decode([GCH.chunk([JSON.parse({"text" => ANSWER}.to_json)], "STOP", metadata)], streamed)
        gc_texts(response).first.citations.should be_empty
      end
    end
  end
end

# Upstream `gemini/streaming/grounding/tests.rs::a_reversed_or_huge_range_is_dropped_without_panicking`:
# the offsets are `u64`, so the frames carry them as raw bytes (`JSON::Any`
# holds `Int64`). A range that reverses, or one whose offsets overflow the
# answer, must not panic the decode; the citation it would have made is dropped
# when it cannot be bound to the answer's own text.
describe "GenerateContent full-width citation ranges" do
  it "drops a reversed or full-width range without panicking" do
    huge = (UInt64::MAX - 1).to_s
    maximal = UInt64::MAX.to_s
    base = GCH.chunk([JSON.parse({"text" => ANSWER}.to_json)], "STOP").to_json
    ranges = [
      %({"partIndex":0,"startIndex":10,"endIndex":5}),
      %({"partIndex":0,"startIndex":#{huge},"endIndex":#{maximal}}),
      %({"partIndex":0,"startIndex":3,"endIndex":#{maximal}}),
    ]
    recitations = [
      %({"startIndex":10,"endIndex":5,"uri":"https://example.com/final"}),
      %({"startIndex":3,"endIndex":#{maximal},"uri":"https://example.com/final"}),
      %({"startIndex":0,"endIndex":#{maximal},"uri":"https://example.com/final"}),
    ]

    ranges.each_with_index do |range, position|
      [true, false].each do |quoted|
        segment = quoted ? "#{range[0..-2]},\"text\":\"Nico\"}" : range
        metadata = %({"groundingMetadata":{"groundingChunks":[{"web":{"uri":"https://example.com/final"}}],"groundingSupports":[{"segment":#{segment},"groundingChunkIndices":[0]}]},"citationMetadata":{"citationSources":[#{recitations[position]}]}})
        body = "#{base[0..-2]},#{metadata[1..]}"
        [false, true].each do |streamed|
          response = GCH.decode_raw([body], streamed)
          text = gc_texts(response).first
          text.citations.each do |citation|
            span = citation.span
            (span.nil? || span.end <= ANSWER.bytesize.to_u64).should be_true
          end
          # The reply itself decoded: its text is whole.
          text.text.should eq(ANSWER)
        end
      end
    end
  end
end
