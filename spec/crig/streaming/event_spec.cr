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

  it "refuses a start that reuses a position" do
    error = parse_error(%([
      {"item":"event","value":{"event":"start","part":1,"kind":"text"}},
      {"item":"event","value":{"event":"start","part":1,"kind":"text"}}
    ]))
    error.kind.should eq(Crig::Streaming::SequenceError::Kind::UnknownPart)
    error.index.should eq(1)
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

# A relayed stream is newline-delimited JSON: a client reads one item at a time,
# without checking it against the items around it (upstream #2723,
# `streaming/event/tests.rs`). `Transcript.parse` stays the one place a sequence
# is checked.
describe "Streaming::StreamEvent read back on its own (v0.44 #2723)" do
  it "reads a part back from its serialized form" do
    part = Crig::Streaming::Part.from_json("7")

    part.index.should eq(7)
    part.to_json.should eq("7")
  end

  it "reads an event back without its order being checked" do
    value = %({"item":"event","value":{"event":"text","part":3,"text":"late"}})

    # The sequence is refused: part 3 never started.
    error = expect_raises(Crig::Streaming::SequenceError) do
      Crig::Streaming::Transcript.parse(JSON.parse("[#{value}]"))
    end
    error.kind.should eq(Crig::Streaming::SequenceError::Kind::UnknownPart)

    # The item itself reads back, and writes the value it was read from.
    item = Crig::Streaming::Item(Crig::Streaming::StreamEvent).from_json(value)
    JSON.parse(item.to_json).should eq(JSON.parse(value))
    item.event.not_nil!.part.index.should eq(3)
    item.event.not_nil!.text.should eq("late")
  end

  it "refuses a misshapen item" do
    # Upstream's `a_misshapen_item_is_refused`: a negative part is no part.
    expect_raises(Crig::Streaming::SequenceError) do
      Crig::Streaming::Item(Crig::Streaming::StreamEvent).from_json(
        %({"item":"event","value":{"event":"text","part":-1,"text":"x"}}),
      )
    end
  end

  it "refuses an event tag or kind it does not model" do
    expect_raises(Crig::Streaming::SequenceError) do
      Crig::Streaming::StreamEvent.from_json(%({"event":"compaction","part":0}))
    end
    expect_raises(Crig::Streaming::SequenceError) do
      Crig::Streaming::StreamEvent.from_json(%({"event":"start","part":0,"kind":"future_kind"}))
    end
  end

  # An image part reads back, checks against its kind, and hands its items back
  # in order (upstream `an_image_part_reads_back_and_names_its_events`).
  it "reads an image part back and names its events" do
    image = Crig::Completion::AssistantContent.image_base64(
      "aGk=",
      Crig::Completion::ImageMediaType::PNG,
    )
    value = JSON.parse(%([
      {"item":"event","value":{"event":"start","part":0,"kind":"reasoning"}},
      {"item":"event","value":{"event":"reasoning","part":0,"text":"hm"}},
      {"item":"event","value":{"event":"start","part":1,"kind":"image"}},
      {"item":"event","value":{"event":"end","part":1,"content":#{image.to_json}}}
    ]))

    transcript = Crig::Streaming::Transcript.parse_prefix(value)
    transcript.events.map(&.name).should eq(["Start", "Reasoning", "Start", "End"])
    transcript.events.last.content.try(&.image).should_not be_nil

    # The items it hands back write the value they were read from.
    items = transcript.into_items
    JSON.parse(items.to_json).should eq(value)
  end

  it "requires a name only on a tool call start" do
    valid = JSON.parse(%([{"item":"event","value":{"event":"start","part":0,"kind":"tool_call","name":"add"}}]))
    Crig::Streaming::Transcript.parse_prefix(valid).size.should eq(1)
    [
      %([{"item":"event","value":{"event":"start","part":0,"kind":"tool_call"}}]),
      %([{"item":"event","value":{"event":"start","part":0,"kind":"text","name":"add"}}]),
    ].each do |value|
      error = expect_raises(Crig::Streaming::SequenceError) { Crig::Streaming::Transcript.parse_prefix(JSON.parse(value)) }
      error.kind.should eq(Crig::Streaming::SequenceError::Kind::WrongKind)
      error.index.should eq(0)
    end
  end

  it "round-trips the tool name on a call start and omits it from a text start" do
    call = JSON.parse(%({"event":"start","part":0,"kind":"tool_call","name":"add"}))
    event = Crig::Streaming::StreamEvent.from_json(call.to_json)
    event.part_kind.should eq(Crig::Streaming::PartKind::ToolCall)
    event.tool_name.should eq("add")
    JSON.parse(event.to_json).should eq(call)
    text = JSON.parse(%({"event":"start","part":1,"kind":"text"}))
    event = Crig::Streaming::StreamEvent.from_json(text.to_json)
    event.tool_name.should be_nil
    JSON.parse(event.to_json).should eq(text)
  end
end
