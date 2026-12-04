require "../../../../support/gemini_interactions_native"

private alias IC = GeminiInteractionsNative

describe "Interactions annotation citations original" do
  it "cites each text item by bytes in both modes and replays all annotations verbatim" do
    text = "Spain won 2–1 in Berlin."
    entries = [
      {"type" => "url_citation", "url" => "https://example.com", "title" => "example.com"},
      {"type" => "file_citation", "document_uri" => "files/report", "file_name" => "report.pdf", "page_number" => 3},
      {"type" => "place_citation", "place_id" => "places/berlin", "name" => "Berlin"},
      {"type" => "word_info"},
    ].map { |entry| JSON.parse(entry.to_json) }
    quoted = ["in Berlin.", "Spain won", "Berlin", "Spain"]
    entries.each_with_index do |entry, index|
      start = text.byte_index(quoted[index]).not_nil!
      entry.as_h["start_index"] = JSON::Any.new(start.to_i64)
      entry.as_h["end_index"] = JSON::Any.new((start + quoted[index].bytesize).to_i64)
    end
    output = JSON.parse({"type" => "model_output", "content" => [{"type" => "text", "text" => text, "annotations" => entries}]}.to_json)
    frames = [
      %({"event_type":"step.start","index":0,"step":{"type":"model_output"}}),
      {"event_type" => "step.delta", "index" => 0, "delta" => {"type" => "text", "text" => "Spain won 2–"}}.to_json,
      {"event_type" => "step.delta", "index" => 0, "delta" => {"type" => "text", "text" => "1 in Berlin."}}.to_json,
      {"event_type" => "step.delta", "index" => 0, "delta" => {"type" => "text_annotation_delta", "annotations" => entries}}.to_json,
      %({"event_type":"step.stop","index":0}),
      %({"event_type":"interaction.completed","interaction":{"model":"#{IC::MODEL}","status":"completed"}}),
    ]
    whole = IC.whole([output])
    streamed = gemini_interactions_stream(frames, IC::MODEL)
    streamed.choice.should eq(whole.choice)
    [whole, streamed].each do |response|
      block = response.choice.first.text.not_nil!
      block.citations.size.should eq(3)
      block.citations.map { |citation| block.cited(citation) }.should eq(quoted.first(3))
      sources = block.citations.map(&.sources.first)
      sources[0].should eq(IC::C::Source.new(IC::C::SourceLocation.url("https://example.com")).title("example.com"))
      sources[1].should eq(IC::C::Source.new(IC::C::SourceLocation.document(id: "files/report", within: IC::C::DocumentRange.pages(3_u32...4_u32))).title("report.pdf"))
      sources[2].should eq(IC::C::Source.new(IC::C::SourceLocation.document(id: "places/berlin")).title("Berlin"))
      IC.replayed(response).should eq([output])
    end
  end
end
