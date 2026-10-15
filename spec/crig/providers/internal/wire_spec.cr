require "../../../spec_helper"

# Ported from `providers/internal/wire/tests.rs` (upstream #2617, #2258).
private struct WireTestEvent
  include JSON::Serializable
  getter type : String
  getter delta : String
end

private struct WireTestChunk
  include JSON::Serializable
  getter choices : Array(JSON::Any)
end

private struct WireEventTypeTagged
  include JSON::Serializable
  getter event_type : String
  getter delta : String
end

private KNOWN_EVENT = ->(event_type : String) { event_type == "text.delta" }

private def classify_tagged(data : String, tag : String = "type")
  Crig::Providers::Internal::Wire.classify_tagged_frame(data, tag, KNOWN_EVENT) do |json|
    WireTestEvent.from_json(json)
  end
end

private def classify_chat(data : String)
  Crig::Providers::Internal::Wire.classify_chat_completions_frame(data) do |json|
    WireTestChunk.from_json(json)
  end
end

private def classify_marker(data : String, keys : Array(String))
  Crig::Providers::Internal::Wire.classify_marker_keyed_frame(data, keys) do |json|
    WireTestChunk.from_json(json)
  end
end

private def classify_untyped(line : Bytes)
  Crig::Providers::Internal::Wire.classify_untyped_line(line) do |json|
    WireTestChunk.from_json(json)
  end
end

describe "Providers::Internal::Wire classify (v0.43)" do
  it "decodes a tagged known frame" do
    event = classify_tagged(%({"type":"text.delta","delta":"hi"}))
    event.kind.known?.should be_true
    event.known.not_nil!.delta.should eq("hi")
  end

  it "classifies a tagged unknown type as unknown" do
    event = classify_tagged(%({"type":"future.event"}))
    event.kind.unknown?.should be_true
    event.event_type.should eq("future.event")
  end

  it "classifies invalid JSON as corrupt" do
    classify_tagged("{not json").kind.corrupt?.should be_true
  end

  it "classifies a known type with a defective payload as corrupt" do
    classify_tagged(%({"type":"text.delta","delta":42})).kind.corrupt?.should be_true
  end

  it "classifies a typeless frame as corrupt" do
    classify_tagged("{}").kind.corrupt?.should be_true
  end

  it "rejects a duplicate discriminator" do
    classify_tagged(%({"type":"text.delta","type":"future.event","delta":"hi"})).kind.corrupt?.should be_true
  end

  it "rejects a duplicated chat object discriminator" do
    classify_chat(%({"object":"chat.completion.chunk","object":"future.thing","data":1})).kind.corrupt?.should be_true
  end

  it "rejects a duplicated choices key" do
    classify_chat(%({"choices":[],"choices":42})).kind.corrupt?.should be_true
  end

  it "still classifies a duplicated non-discriminator key" do
    event = classify_tagged(%({"type":"text.delta","ignored":1,"ignored":2,"delta":"hi"}))
    event.kind.known?.should be_true
    event.known.not_nil!.delta.should eq("hi")
  end

  it "decodes a recognizable chat chunk" do
    classify_chat(%({"choices":[]})).kind.known?.should be_true
  end

  it "classifies unrecognizable chat JSON as unknown" do
    event = classify_chat(%({"object":"ping"}))
    event.kind.unknown?.should be_true
    event.event_type.should eq("ping")
  end

  it "classifies a recognizable chat chunk with a defective payload as corrupt" do
    classify_chat(%({"choices":42})).kind.corrupt?.should be_true
  end

  it "classifies invalid chat JSON as corrupt" do
    classify_chat("{not json").kind.corrupt?.should be_true
  end

  it "skips non-object JSON as unknown, never corrupt, on every classifier" do
    ["null", "[]", "42", %("ping")].each do |frame|
      classify_chat(frame).kind.unknown?.should be_true
      classify_tagged(frame).kind.unknown?.should be_true
    end
  end

  it "honors a non-`type` tag name" do
    known = ->(event_type : String) { event_type == "step.delta" }
    event = Crig::Providers::Internal::Wire.classify_tagged_frame(%({"event_type":"step.delta","delta":"hi"}), "event_type", known) do |json|
      WireEventTypeTagged.from_json(json)
    end
    event.kind.known?.should be_true

    unknown = Crig::Providers::Internal::Wire.classify_tagged_frame(%({"event_type":"future.event"}), "event_type", known) do |json|
      WireEventTypeTagged.from_json(json)
    end
    unknown.kind.unknown?.should be_true
    unknown.event_type.should eq("future.event")
  end

  it "decodes a marker-keyed recognizable chunk" do
    classify_marker(%({"choices":[]}), ["choices", "usage"]).kind.known?.should be_true
  end

  it "classifies marker-keyed unrecognizable JSON as unknown and names its keys" do
    event = classify_marker(%({"noise":true,"other":1}), ["choices", "usage"])
    event.kind.unknown?.should be_true
    event.event_type.should eq("noise,other")
  end

  it "classifies a marker-keyed recognizable chunk with a defective payload as corrupt" do
    classify_marker(%({"choices":42}), ["choices"]).kind.corrupt?.should be_true
  end

  it "classifies invalid marker-keyed JSON as corrupt" do
    classify_marker("{not json", ["choices"]).kind.corrupt?.should be_true
  end

  it "classifies an untyped line as known or corrupt" do
    classify_untyped(%({"choices":[]}).to_slice).kind.known?.should be_true
    classify_untyped("{not json".to_slice).kind.corrupt?.should be_true
  end
end
