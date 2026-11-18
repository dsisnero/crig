require "../../spec_helper"

# Ported from `streaming/event/tests.rs` (upstream #2419, #2617).
private def text_end(part : Int32, text : String) : String
  %({"item":"event","value":{"event":"end","part":#{part},"content":{"type":"text","text":#{text.to_json}}}})
end

private def parse(value : String) : Crig::Streaming::Transcript
  Crig::Streaming::Transcript.parse(JSON.parse(value))
end

private def parse_error(value : String) : Crig::Streaming::SequenceError
  expect_raises(Crig::Streaming::SequenceError) do
    Crig::Streaming::Transcript.parse(JSON.parse(value))
  end
end

describe "Streaming::Transcript (v0.43)" do
  it "round-trips a writer sequence through JSON" do
    value = JSON.parse(%([
      {"item":"event","value":{"event":"start","part":0,"kind":"text"}},
      {"item":"event","value":{"event":"text","part":0,"text":"hi"}},
      {"item":"unknown","value":{"type":"web_search_call"}},
      #{text_end(0, "hi")}
    ]))
    transcript = Crig::Streaming::Transcript.parse(value)
    transcript.size.should eq(4)
    JSON.parse(transcript.to_json).should eq(value)
    back = Crig::Streaming::Transcript.from_json(value.to_json)
    back.should eq(transcript)
  end

  it "refuses an event for a part that never started" do
    error = parse_error(%([{"item":"event","value":{"event":"text","part":0,"text":"hi"}}]))
    error.kind.should eq(Crig::Streaming::SequenceError::Kind::UnknownPart)
    error.index.should eq(0)
  end

  it "refuses a start that skips a position" do
    error = parse_error(%([{"item":"event","value":{"event":"start","part":1,"kind":"text"}}]))
    error.kind.should eq(Crig::Streaming::SequenceError::Kind::UnknownPart)
    error.index.should eq(0)
  end

  it "refuses a part that grows after its end" do
    error = parse_error(%([
      {"item":"event","value":{"event":"start","part":0,"kind":"text"}},
      #{text_end(0, "")},
      {"item":"event","value":{"event":"text","part":0,"text":"late"}}
    ]))
    error.kind.should eq(Crig::Streaming::SequenceError::Kind::EndedTwice)
    error.index.should eq(2)
  end

  it "refuses a fragment of another kind" do
    error = parse_error(%([
      {"item":"event","value":{"event":"start","part":0,"kind":"text"}},
      {"item":"event","value":{"event":"reasoning","part":0,"text":"no"}}
    ]))
    error.kind.should eq(Crig::Streaming::SequenceError::Kind::WrongKind)
    error.index.should eq(1)
  end

  it "treats an open part as a prefix but not a transcript" do
    value = %([
      {"item":"event","value":{"event":"start","part":0,"kind":"text"}},
      {"item":"event","value":{"event":"text","part":0,"text":"cut"}}
    ])
    error = parse_error(value)
    error.kind.should eq(Crig::Streaming::SequenceError::Kind::Unclosed)
    error.index.should eq(0)

    prefix = Crig::Streaming::Transcript.parse_prefix(JSON.parse(value))
    prefix.events.size.should eq(2)
  end

  it "checks each pushed item against the items before it" do
    transcript = Crig::Streaming::Transcript.parse_prefix(JSON.parse(%([
      {"item":"event","value":{"event":"start","part":0,"kind":"text"}}
    ])))
    ending = Crig::Streaming::Transcript.parse_prefix(JSON.parse(%([
      {"item":"event","value":{"event":"start","part":0,"kind":"text"}},
      #{text_end(0, "hi")}
    ]))).into_items.last
    transcript.push(ending)
    error = expect_raises(Crig::Streaming::SequenceError) { transcript.push(ending) }
    error.kind.should eq(Crig::Streaming::SequenceError::Kind::EndedTwice)
    error.index.should eq(2)
  end

  # An item is `{"item": …, "value": …}`; upstream's serde derive makes the
  # value mandatory for both arms, so an unmodeled payload that states no value
  # is a malformed sequence rather than a payload of nothing. A stated `null` is
  # a value and is kept.
  it "refuses an item that carries no value" do
    unknown = parse_error(%([{"item":"unknown"}]))
    unknown.kind.should eq(Crig::Streaming::SequenceError::Kind::Shape)

    event = parse_error(%([{"item":"event"}]))
    event.kind.should eq(Crig::Streaming::SequenceError::Kind::Shape)

    stated_null = Crig::Streaming::Transcript.parse(JSON.parse(%([
      {"item":"unknown","value":null},
      {"item":"event","value":{"event":"start","part":0,"kind":"text"}},
      #{text_end(0, "hi")}
    ])))
    stated_null.items.first.unknown.not_nil!.value.raw.should be_nil
  end
end
