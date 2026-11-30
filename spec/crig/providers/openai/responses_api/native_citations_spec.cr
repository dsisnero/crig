require "../../../../spec_helper"
require "../../../../support/responses_native_history"

private def native_cited_message
  JSON.parse(<<-JSON
    {"type":"message","id":"msg_cited","role":"assistant","status":"completed","content":[
      {"type":"output_text","text":"Rig is a Rust library. ","annotations":[
        {"type":"url_citation","start_index":0,"end_index":22,"url":"https://rig.rs","title":"Rig"},
        {"type":"file_citation","index":22,"file_id":"file-1","filename":"notes.md"}]},
      {"type":"output_text","text":"See the chart.","annotations":[
        {"type":"container_file_citation","start_index":0,"end_index":14,"container_id":"cntr_1","file_id":"cfile_2","filename":"chart.png"},
        {"type":"file_path","index":14,"file_id":"file-3"},
        {"type":"future_citation","index":0},
        {"type":"url_citation","start_index":0,"end_index":3}]}]}
    JSON
  )
end

private def native_cited_events(message : JSON::Any)
  [JSON.parse(%({"type":"response.output_item.done","output_index":0,"item":#{message.to_json}})), JSON.parse(%({"type":"response.completed","response":#{ResponsesNativeHistory.body(JSON::Any.new([message])).to_json}}))]
end

describe "Responses canonical citations (v0.44 streaming/tests.rs)" do
  it "cites the whole block for every annotation type on both routes" do
    message = native_cited_message
    unary = ResponsesNativeHistory.whole(JSON::Any.new([message]))
    streamed, _ = ResponsesNativeHistory.decode(native_cited_events(message))
    expected = [
      Crig::Completion::Source.new(Crig::Completion::SourceLocation.url("https://rig.rs")).title("Rig"),
      Crig::Completion::Source.new(Crig::Completion::SourceLocation.file("file-1", "notes.md")),
      Crig::Completion::Source.new(Crig::Completion::SourceLocation.file("cfile_2", "chart.png", "cntr_1")),
      Crig::Completion::Source.new(Crig::Completion::SourceLocation.file("file-3")),
    ]
    [unary, streamed].each do |response|
      text = response.choice[0].text || raise "text"
      text.citations.map(&.span).should eq([nil, nil, nil, nil])
      text.citations.map(&.sources).should eq(expected.map { |source| [source] })
      response.choice[0].native_item.should eq(message)
      ResponsesNativeHistory.input(response)[1].should eq(message)
    end
    unary.choice.should eq(streamed.choice)
  end

  it "cites a restated message once" do
    response, _ = ResponsesNativeHistory.decode(native_cited_events(native_cited_message))
    response.choice[0].text.try(&.citations.size).should eq(4)
  end

  it "retains malformed and unknown annotations only in native data" do
    message = native_cited_message
    message["content"].as_a[0].as_h["annotations"] = JSON.parse(%([null,7,{"type":"url_citation","url":""},{"type":"file_path","file_id":7},{"type":"url_citation","url":"https://ok","title":""}]))
    message["content"].as_a[1].as_h["annotations"] = JSON::Any.new(false)
    response = ResponsesNativeHistory.whole(JSON::Any.new([message]))
    text = response.choice[0].text || raise "text"
    text.citations.size.should eq(1)
    text.citations[0].sources[0].title.should be_nil
    response.choice[0].native_item.should eq(message)
  end

  it "reconstructs omitted done text with empty annotations as the pin states" do
    message = native_cited_message
    message["content"].as_a[0].as_h.delete("text")
    message["content"].as_a[1].as_h.delete("text")
    delta = JSON.parse(%({"type":"response.output_text.delta","output_index":0,"delta":"answer"}))
    response, _ = ResponsesNativeHistory.decode([delta] + native_cited_events(message))
    text = response.choice[0].text || raise "text"
    text.text.should eq("answer")
    text.citations.should be_empty
    response.choice[0].native_item.try(&.["content"]).should eq(JSON.parse(%([{"type":"output_text","text":"answer","annotations":[]}])))
  end
end
