require "../../../spec_helper"

# Characterization specs for the classifier composition helpers in
# `providers/internal/wire.rs` (upstream #2617, #2258). Upstream documents
# these contracts but has no dedicated test cells for them; the behavior is
# pinned here from the upstream source.
private def known_event : Crig::Wire::WireEvent(JSON::Any)
  Crig::Wire::WireEvent(JSON::Any).known(JSON.parse(%({"ok":true})))
end

private def unknown_event : Crig::Wire::WireEvent(JSON::Any)
  Crig::Wire::WireEvent(JSON::Any).unknown("evt", Crig::Streaming::UnknownPayload.new(JSON.parse(%({"u":1}))))
end

private def corrupt_event(message : String = "corrupt") : Crig::Wire::WireEvent(JSON::Any)
  Crig::Wire::WireEvent(JSON::Any).corrupt(JSON::ParseException.new(message, 0, 0))
end

private def parse_error(message : String) : JSON::ParseException
  JSON::ParseException.new(message, 0, 0)
end

describe "Providers::Internal::Wire repair/or helpers (v0.43)" do
  describe "classify_with_repair" do
    it "passes a known classification through" do
      result = Crig::Providers::Internal::Wire.classify_with_repair(
        "x",
        ->(s : String) { known_event },
        ->(s : String) { nil },
        ->(e : JSON::ParseException) { e },
        -> { parse_error("still") },
      )
      result.kind.known?.should be_true
    end

    it "classifies a repaired frame that decodes" do
      result = Crig::Providers::Internal::Wire.classify_with_repair(
        "bad",
        ->(s : String) { s == "repaired" ? known_event : corrupt_event },
        ->(s : String) { "repaired" },
        ->(e : JSON::ParseException) { e },
        -> { parse_error("still") },
      )
      result.kind.known?.should be_true
    end

    it "unrepairable keeps the harness's error" do
      result = Crig::Providers::Internal::Wire.classify_with_repair(
        "bad",
        ->(s : String) { corrupt_event("first") },
        ->(s : String) { nil },
        ->(e : JSON::ParseException) { parse_error("unrepairable") },
        -> { parse_error("still") },
      )
      result.kind.corrupt?.should be_true
      result.error.not_nil!.message.to_s.should contain("unrepairable")
    end

    it "a repaired frame that still fails is the harness's still-corrupt error" do
      result = Crig::Providers::Internal::Wire.classify_with_repair(
        "bad",
        ->(s : String) { corrupt_event("first") },
        ->(s : String) { "repaired" },
        ->(e : JSON::ParseException) { e },
        -> { parse_error("still corrupt") },
      )
      result.kind.corrupt?.should be_true
      result.error.not_nil!.message.to_s.should contain("still corrupt")
    end
  end

  describe "classify_or" do
    it "passes the first classification through when it is known or unknown" do
      Crig::Providers::Internal::Wire
        .classify_or("x", ->(s : String) { known_event }, ->(s : String) { corrupt_event("then") })
        .kind.known?.should be_true
      Crig::Providers::Internal::Wire
        .classify_or("x", ->(s : String) { unknown_event }, ->(s : String) { known_event })
        .kind.unknown?.should be_true
    end

    it "uses the fallback's known event when the first is corrupt" do
      result = Crig::Providers::Internal::Wire.classify_or(
        "x",
        ->(s : String) { corrupt_event("first") },
        ->(s : String) { known_event },
      )
      result.kind.known?.should be_true
    end

    it "keeps the fallback's error when the fallback is also corrupt" do
      result = Crig::Providers::Internal::Wire.classify_or(
        "x",
        ->(s : String) { corrupt_event("first") },
        ->(s : String) { corrupt_event("then") },
      )
      result.error.not_nil!.message.to_s.should contain("then")
    end

    it "keeps the first error when the fallback is unknown" do
      result = Crig::Providers::Internal::Wire.classify_or(
        "x",
        ->(s : String) { corrupt_event("first") },
        ->(s : String) { unknown_event },
      )
      result.error.not_nil!.message.to_s.should contain("first")
    end
  end

  describe "classify_or_untagged" do
    it "keeps the first error when the frame carries the tag" do
      result = Crig::Providers::Internal::Wire.classify_or_untagged(
        %({"type":"weird"}),
        "type",
        ->(s : String) { corrupt_event("first") },
        ->(s : String) { known_event },
      )
      result.kind.corrupt?.should be_true
      result.error.not_nil!.message.to_s.should contain("first")
    end

    it "falls back when the frame carries no tag" do
      result = Crig::Providers::Internal::Wire.classify_or_untagged(
        %({"other":1}),
        "type",
        ->(s : String) { corrupt_event("first") },
        ->(s : String) { known_event },
      )
      result.kind.known?.should be_true
    end
  end
end
