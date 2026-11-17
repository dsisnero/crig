require "../../spec_helper"

# Ported from `observe/mod.rs` (upstream #2502, #2582): the observation
# vocabulary's own data — where a fact was seen, who said it, and why — travels
# as data, so a trace built by any emitter can be read by any consumer.
module Crig::Observe
  describe Stage do
    it "spells every stage the pipeline can report" do
      {
        Stage::Gate     => "gate",
        Stage::Dispatch => "dispatch",
        Stage::Handler  => "handler",
        Stage::Collect  => "collect",
        Stage::Judge    => "judge",
        Stage::Runtime  => "runtime",
        Stage::Host     => "host",
      }.each do |stage, wire|
        stage.to_wire.should eq(wire)
        Stage.parse(wire).should eq(stage)
      end

      Stage.values.size.should eq(7)
    end
  end

  describe Emitter do
    it "carries a stable name and an optional version" do
      named = Emitter.named("rig-ecs/bus")
      named.name.should eq("rig-ecs/bus")
      named.version.should be_nil
      named.unknown?.should be_false

      versioned = Emitter.versioned("suite", "2")
      versioned.name.should eq("suite")
      versioned.version.should eq("2")

      unknown = Emitter.unknown
      unknown.name.should eq("unknown")
      unknown.unknown?.should be_true
    end

    it "writes a version only when it has one" do
      Emitter.named("bus").to_json.should eq(%({"name":"bus"}))
      Emitter.versioned("bus", "3").to_json.should eq(%({"name":"bus","version":"3"}))
    end
  end

  describe Reason do
    it "keys on its code and keeps a detail for a reader" do
      code = Reason.code("layer_discarded")
      code.code.should eq("layer_discarded")
      code.detail.should be_nil

      detailed = Reason.with_detail("intake_bound", "the queue held 16")
      detailed.code.should eq("intake_bound")
      detailed.detail.should eq("the queue held 16")

      Reason.unknown.code.should eq("unknown")
    end

    it "takes a report's kind as its code and its message as the detail" do
      report = Crig::ProviderError.request("could not build the request").report
      reason = Reason.from_report(report)

      reason.code.should eq(Crig::ErrorKind::Request.code)
      reason.detail.should eq("RequestError: could not build the request")
    end
  end
end
