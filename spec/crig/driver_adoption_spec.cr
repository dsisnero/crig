require "../spec_helper"

# Upstream tests/driver_adoption.rs: the driver owns unknown/corrupt policy,
# and WARN logs never inspect a provider payload. Crystal's syntax parser keeps
# comments, literal braces and multiline blocks from steering these guards.
describe "driver adoption source guards" do
  it "keeps every wire-event policy site in the driver or classify layer" do
    sources = SerdeWall.shipped_sources
    sources.size.should be > 100
    sources.map(&.[0]).should contain("crig/driver.cr")
    sources.map(&.[0]).should contain("crig/providers/internal/wire.cr")
    sources.map(&.[0]).should contain("crig/providers/anthropic/wire/messages_decoder.cr")

    mentions = 0
    violations = sources.flat_map do |(path, source)|
      sites = DriverAdoption.triage_sites(source)
      if DriverAdoption.policy_home?(path)
        mentions += sites.size
        [] of String
      else
        sites.map { |line| "#{path}:#{line}" }
      end
    end
    mentions.should be > 0
    violations.should be_empty
  end

  it "keeps classify-layer exemptions separate from the serde wall" do
    ["crig/providers/fake/wire.cr", "crig/providers/fake/wire/chat.cr",
     "crig/providers/gemini/interactions_api/interactions_decoder.cr"].each do |path|
      DriverAdoption.policy_home?(path).should be_true
      SerdeWall.target?(path, "WireEvent WireFrame").should be_true
    end
    SerdeWall::ALLOWED_POLICY_HOMES.each do |path|
      DriverAdoption.policy_home?(path).should be_true
      SerdeWall.target?(path, "WireEvent WireFrame").should be_false
    end
  end

  it "does not exempt a foreign adapter because its basename matches a core file" do
    path = "foreign/streaming/adapter.cr"
    DriverAdoption.policy_home?(path).should be_false
    DriverAdoption.policy_home?("foreign/driver.cr").should be_false
    SerdeWall.target?(path, "WireEvent").should be_true
    DriverAdoption.triage_sites("WireEvent(String).unknown(kind, payload)").should eq([1])
  end

  it "finds explicit constructors, variants and policy reads of classified events" do
    [
      "WireEvent(String).unknown(kind, payload)",
      "WireEvent(Tuple(String, JSON::Any)).corrupt(error)",
      "WireEvent(String).unrecognized(kind, detail)",
      "WireEvent(String).malformed(message)",
      "Crig::Wire::WireEvent::Kind::Unknown",
      "def policy(event : WireEvent(String)); event.kind.unknown?; end",
      "event = decoder.classify(frame); case event.kind; when .unknown?; nil; end",
      "decoder.classify(frame).kind.corrupt?",
    ].each do |source|
      DriverAdoption.triage_sites(source).should_not be_empty
    end
    DriverAdoption.triage_sites(%q(# WireEvent(String).unknown(kind, payload)
      "WireEvent(String).corrupt(error)"
      image.data.kind.unknown?
    )).should be_empty
  end

  it "never debug-prints payloads in shipped streaming WARN logs" do
    scanned = 0
    warnings = 0
    violations = SerdeWall.shipped_sources.flat_map do |(path, source)|
      next [] of String unless SerdeWall.target?(path, source)

      scanned += 1
      report = DriverAdoption.warn_sites(source)
      warnings += report.warnings
      report.violations.map { |line| "#{path}:#{line}" }
    end
    scanned.should be > 5
    warnings.should be > 0
    violations.should be_empty
  end

  it "catches each Crystal debug-capture spelling throughout a WARN invocation" do
    [
      %q(Log.warn { frame.inspect }),
      %q(logger.warn { "bad frame: #{frame.inspect}" }),
      %q(Log.warn { frame.pretty_inspect }),
      %q(Log.warn { frame.inspect(io) }),
      %q(Log.warn { frame.to_json }),
      %q(Log.warn { frame.to_pretty_json }),
      %q(Log.warn { "%p" % frame }),
      %q(Log.warn { sprintf("%20.3p", frame) }),
      %q(Log.warn { |entry| entry.emit("bad", payload: frame.inspect) }),
      %q(W = Log; W.warn { frame.inspect }),
      "Log.warn do\n # unmatched ) } end cannot truncate the block\n frame.inspect\nend",
      "Log.warn { %q(unbalanced \" )\n frame.inspect\n}",
    ].each do |source|
      DriverAdoption.warn_sites(source).violations.should_not be_empty
    end
    DriverAdoption.warn_sites("Log.warn do\n # )\n frame.inspect\nend").violations.should eq([1])
  end

  it "cannot hide a guard site in an unexpanded macro body" do
    DriverAdoption.warn_sites(%q(macro leaking; Log.warn { frame.inspect }; end))
      .violations.should_not be_empty
    DriverAdoption.triage_sites(%q(macro policy; WireEvent(String).corrupt(error); end))
      .should_not be_empty
  end

  it "accepts structural logging and ignores debug text in comments and literals" do
    [
      %q(Log.warn { "skipping unmodeled wire payload; bytes=#{size}" }),
      %q(Log.warn { "arguments_delta at step #{index} has no open call" }),
      %q(Log.warn { frame.kind.inspect }),
      %q(Log.warn { frame.class.inspect }),
      %q(Log.warn { "why frame.inspect?" }),
      "# Log.warn { frame.inspect }\nLog.warn { \"safe\" }",
      %q(Log.debug { frame.inspect }),
      %q(Log.warn { "dropped #{count} frames" }),
    ].each do |source|
      DriverAdoption.warn_sites(source).violations.should be_empty
    end
  end

  it "fails loudly when the source cannot be parsed" do
    expect_raises(Exception) { DriverAdoption.warn_sites("Log.warn do") }
    expect_raises(Exception) { DriverAdoption.triage_sites("def policy(") }
  end
end
