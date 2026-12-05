require "../spec_helper"

# The serde policy wall (upstream `tests/driver_adoption.rs`'s
# `provider_streaming_modules_never_raw_parse_the_wire`, v0.44 #2680): no
# provider streaming module raw-parses the wire without an argued justification,
# and a justification cannot outlive the parse it covered.
describe "the serde policy wall" do
  it "scans the modules it exists for" do
    report = SerdeWall.scan(SerdeWall.allowlist)

    # A scope that collapsed to nothing would pass vacuously.
    report.walked.should be > 100
    report.scanned.should contain("crig/providers/anthropic/wire/messages_decoder.cr")
    report.scanned.should contain("crig/providers/openai/responses_api/classifier.cr")
    report.scanned.should contain("crig/providers/openai/wire/chat/stream_decoder.cr")
    # A classifier is the wall's target too: naming the triage variants is no
    # licence to raw-parse the wire.
    report.scanned.should contain("crig/providers/openai/wire/chat/frame_shape.cr")
  end

  it "finds no raw parse of the wire outside a justified site" do
    report = SerdeWall.scan(SerdeWall.allowlist)

    report.violations.map(&.to_s).should be_empty
    report.stale.map(&.to_s).should be_empty
  end

  it "fails on an allowlist entry that covers no shipped line" do
    entries = SerdeWall.allowlist + [
      SerdeWall::Entry.new("crig/providers/nowhere/streaming.cr", "JSON.parse(", "a parse that no longer exists"),
    ]

    report = SerdeWall.scan(entries)

    report.stale.map(&.to_s).should eq([
      SerdeWall::Stale.new("crig/providers/nowhere/streaming.cr", "JSON.parse(").to_s,
    ])
  end

  # The scanner itself, so a wall that stopped looking cannot pass.
  it "catches an unlisted parse and accepts a listed one" do
    path = "crig/providers/fake/streaming.cr"
    source = <<-CR
      module Fake
        def classify(data)
          # a comment may discuss JSON.parse(data) freely
          JSON.parse(data)
          Chunk.from_json(data)
        end
      end
      CR
    used = Set(Int32).new

    SerdeWall.scan_source(path, source, [] of SerdeWall::Entry, used)
      .map(&.line).should eq([4, 5])

    listed = [SerdeWall::Entry.new("providers/fake/streaming.cr", "JSON.parse(data)", "the classifier's own read")]
    SerdeWall.scan_source(path, source, listed, used)
      .map(&.line).should eq([5])
    used.should eq(Set{0})
  end

  it "scans typed reads as well as untyped JSON parsing" do
    source = <<-CR
      JSON.parse(data)
      Chunk.from_json(data)
      Chunk.from_json_value(value)
      JSON::PullParser.new(data)
      def self.from_json(data); JSON.parse(data); end
      def self.from_json(data : String) : self
      CR
    SerdeWall.scan_source("providers/fake/streaming.cr", source, ([] of SerdeWall::Entry), Set(Int32).new)
      .map(&.line).should eq([1, 2, 3, 4, 5])
  end

  it "requires every allowlist field, including the justification" do
    [" | JSON.parse(data) | reason", "streaming.cr | | reason", "streaming.cr | JSON.parse(data) | "].each do |entry|
      expect_raises(Exception, /path \| snippet \| justification/) do
        SerdeWall.parse_allowlist(entry)
      end
    end
  end

  it "scopes future helpers by machinery and exempts only the named homes" do
    SerdeWall.target?("crig/providers/future/sse.cr", "WireFrame").should be_true
    SerdeWall.target?("crig/providers/future/sse.cr", "def request; end").should be_false
    SerdeWall.target?("crig/providers/future/adapter.cr", "WireEvent").should be_true
    SerdeWall.target?("crig/providers/future/wire/chat.cr", "WireEvent").should be_true
    SerdeWall.target?("crig/providers/future/websocket.cr", "").should be_true
    SerdeWall::ALLOWED_POLICY_HOMES.each do |home|
      SerdeWall.target?(home, "WireEvent WireFrame triage(").should be_false
    end
  end
end
