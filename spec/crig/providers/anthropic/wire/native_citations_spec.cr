require "../../../../spec_helper"
require "../../../../support/messages_native_history"
private alias MCI = MessagesNativeHistory

private def mci_cases
  [
    {"The grass is green.", JSON.parse(%({"type":"char_location","cited_text":"The grass is green.","document_index":0,"document_title":"Lawn","start_char_index":0,"end_char_index":20,"file_id":"file_1"})), %({"location":{"type":"document","index":0,"id":"file_1","within":{"unit":"chars","start":0,"end":20}},"title":"Lawn","cited_text":"The grass is green."})},
    {"Pages two and three.", JSON.parse(%({"type":"page_location","cited_text":"Two. Three.","document_index":1,"document_title":null,"start_page_number":2,"end_page_number":4})), %({"location":{"type":"document","index":1,"within":{"unit":"pages","start":2,"end":4}},"cited_text":"Two. Three."})},
    {"Block one.", JSON.parse(%({"type":"content_block_location","cited_text":"One.","document_index":2,"document_title":"Blocks","start_block_index":1,"end_block_index":2})), %({"location":{"type":"document","index":2,"within":{"unit":"blocks","start":1,"end":2}},"title":"Blocks","cited_text":"One."})},
    {"Café opens at nine.", JSON.parse(%({"type":"search_result_location","cited_text":"Opens 9am.","source":"https://example.com/cafe","title":"Café","search_result_index":3,"start_block_index":0,"end_block_index":1})), %({"location":{"type":"search_result","index":3,"source":"https://example.com/cafe","blocks":{"start":0,"end":1}},"title":"Café","cited_text":"Opens 9am."})},
    {"Rust 2.0 shipped.", JSON.parse(%({"type":"web_search_result_location","cited_text":"Rust 2.0 is out.","url":"https://example.com/rust","title":"Rust","encrypted_index":"Eo8B"})), %({"location":{"type":"url","url":"https://example.com/rust"},"title":"Rust","cited_text":"Rust 2.0 is out."})},
    {"Unknown.", JSON.parse(%({"type":"frobnicate_location","cited_text":"?"})), nil},
  ]
end

describe "Messages canonical citation projection" do
  it "resolves every documented location identically in both modes on every dialect" do
    cases = mci_cases
    content = cases.map { |text, citation, _| JSON.parse({"type" => "text", "text" => text, "citations" => [citation]}.to_json) }
    blocks = cases.map_with_index do |(text, citation, _), index|
      MCI.block(index, JSON.parse(%({"type":"text","text":"","citations":null})), [JSON.parse({"type" => "citations_delta", "citation" => citation}.to_json), JSON.parse({"type" => "text_delta", "text" => text}.to_json)])
    end
    MCI::A::Wire::Dialects.all.each do |dialect|
      wire = MCI.wire(dialect)
      [false, true].each do |streamed|
        response = MCI.decode(streamed ? MCI.reply(blocks) : [MCI.whole(content)], streamed, wire)
        response.choice.size.should eq(cases.size)
        cases.each_with_index do |(expected_text, raw, expected), index|
          block = response.choice[index]
          text = block.text || raise "text"
          text.text.should eq(expected_text)
          block.native_item.try(&.["citations"]).should eq(JSON::Any.new([raw]))
          if expected
            text.citations.size.should eq(1)
            text.citations[0].span.should be_nil
            text.citations[0].sources.should eq([MCI::C::Source.from_json(expected)])
          else
            text.citations.should be_empty
          end
        end
      end
    end
  end

  it "keeps unresolvable citations in native items without canonical sources" do
    JSON.parse(%([{"type":"web_search_result_location","cited_text":"x"},{"type":"search_result_location","cited_text":"x","search_result_index":0},"not an object"])).as_a.each do |raw|
      response = MCI.decode(MCI.reply([MCI.block(0, JSON.parse(%({"type":"text","text":"Claim."})), [JSON.parse({"type" => "citations_delta", "citation" => raw}.to_json)])]))
      response.choice[0].text.try(&.citations).should eq([] of MCI::C::Citation)
      response.choice[0].native_item.try(&.["citations"]).should eq(JSON::Any.new([raw]))
    end
  end

  it "cites a bare source whether the citation opens or arrives before the text" do
    citation = JSON.parse(%({"type":"web_search_result_location","url":"https://example.com/rust"}))
    [false, true].each do |delta|
      start = JSON.parse(%({"type":"text","text":""}))
      start.as_h["citations"] = JSON::Any.new([citation]) unless delta
      deltas = [] of JSON::Any
      deltas << JSON.parse({"type" => "citations_delta", "citation" => citation}.to_json) if delta
      deltas << JSON.parse(%({"type":"text_delta","text":"Rust 2.0 shipped."}))
      response = MCI.decode(MCI.reply([MCI.block(0, start, deltas)]))
      text = response.choice[0].text || raise "text"
      text.text.should eq("Rust 2.0 shipped.")
      text.citations.size.should eq(1)
      text.citations[0].span.should be_nil
      text.citations[0].sources.should eq([MCI::C::Source.new(MCI::C::SourceLocation.url("https://example.com/rust"))])
    end
  end

  it "appends citation deltas to a null or empty opening list" do
    citation = mci_cases[0][1]
    [JSON::Any.new(nil), JSON.parse("[]")].each do |opening|
      item = JSON.parse(%({"type":"text","text":""}))
      item.as_h["citations"] = opening
      deltas = [JSON.parse({"type" => "citations_delta", "citation" => citation}.to_json), JSON.parse(%({"type":"text_delta","text":"the grass is green"}))]
      response = MCI.decode(MCI.reply([MCI.block(0, item, deltas)]))
      response.choice[0].text.try(&.text).should eq("the grass is green")
      response.choice[0].native_item.try(&.["citations"]).should eq(JSON::Any.new([citation]))
    end
  end
end
