require "../../spec_helper"

# What a wire answers for each generation option (ported from
# `completion/options/mapping.rs`, upstream v0.44 #2750): `OptionFields` is the
# request's options as a wire reads them, `Mapping` is one answer, and
# `OptionMap` holds one answer per option. Neither the fields nor the map has a
# default, so a new option fails to compile in every wire until it answers.
private alias Fields = Crig::Completion::Options::OptionFields
private alias Mapping = Crig::Completion::Options::Mapping
private alias OptionMap = Crig::Completion::Options::OptionMap
private alias Options = Crig::Completion::Options::GenerationOptions
private alias Effort = Crig::Completion::Options::Effort

private def everything_for_test : Options
  Options.new
    .reasoning(Effort::Low)
    .cache(Crig::Completion::Options::CacheRetention::Long)
    .service_tier(Crig::Completion::Options::ServiceTier::Flex)
    .verbosity(Crig::Completion::Options::Verbosity::Low)
    .parallel_tool_calls(true)
    .top_p(0.1)
    .seed(1_u64)
    .stop(["END"])
end

describe Crig::Completion::Options::OptionFields do
  it "carries the set options and leaves the policy out" do
    options = Options.new
      .reasoning(Effort::High)
      .cache(Crig::Completion::Options::CacheRetention::Short)
      .top_p(0.5)
      .seed(7_u64)
      .stop(["END"])
      .on_unsupported(Crig::Completion::Options::OnUnsupported::Ignore)

    fields = options.fields
    fields.reasoning.should eq(Crig::Completion::Options::Reasoning.effort(Effort::High))
    fields.cache.should eq(Crig::Completion::Options::CacheRetention::Short)
    fields.top_p.should eq(0.5)
    fields.seed.should eq(7_u64)
    fields.stop.should eq(["END"])
    fields.service_tier.should be_nil
    fields.verbosity.should be_nil
    fields.parallel_tool_calls.should be_nil

    # The policy is not an option a wire maps: it says what happens to a
    # refusal, so it is answered by the merge, not by `map_options`.
    fields.responds_to?(:on_unsupported).should be_false
  end

  it "reports what is set in the map's field order" do
    Fields.new(stop: ["A"]).set.should eq(
      [false, false, false, false, false, false, false, true],
    )
    everything_for_test.fields.set.should eq(
      [true, true, true, true, true, true, true, true],
    )
    Fields.new.set.should eq([false, false, false, false, false, false, false, false])
  end
end

describe Crig::Completion::Options::Mapping do
  it "answers nothing for an unset option and the block's answer for a set one" do
    set = Mapping.of(Effort::Low) { |_| Mapping.send(JSON.parse(%({"thinking":{"type":"enabled"}}))) }
    unset = Mapping.of(nil.as(Effort?)) { |_| Mapping.place }

    unset.nothing?.should be_true
    set.nothing?.should be_false
    set.kind.should eq(Mapping::Kind::Send)
    set.sent_value.should eq(JSON.parse(%({"thinking":{"type":"enabled"}})))
  end

  it "answers nothing for an empty stop list and the block's answer otherwise" do
    Mapping.of_stop([] of String) { |_| Mapping.place }.nothing?.should be_true

    refused = Mapping.of_stop(["END"]) { |stop| Mapping.unsupported("no stop sequences: #{stop.join}") }
    refused.kind.should eq(Mapping::Kind::Unsupported)
    refused.reason.should eq("no stop sequences: END")
  end

  it "carries the payload each answer states" do
    Mapping.place.kind.should eq(Mapping::Kind::Place)
    Mapping.place.value.should be_nil
    Mapping.omit("the default").reason.should eq("the default")
    Mapping.unsupported("no cache control").reason.should eq("no cache control")
    Mapping.send(JSON.parse(%({"a":1}))).value.should eq(JSON.parse(%({"a":1})))
    Mapping.nothing.reason.should be_nil
  end
end

describe Crig::Completion::Options::OptionMap do
  # The map's field order is the order the one merge and its refusal check walk,
  # so it is pinned: a field added without a slot here would be merged silently.
  it "names every option in field order" do
    map = OptionMap.new(
      Mapping.nothing,
      Mapping.place,
      Mapping.omit("the default"),
      Mapping.unsupported("no verbosity"),
      Mapping.send(JSON.parse(%({"parallel_tool_calls":false}))),
      Mapping.send(JSON.parse(%({"top_p":0.5}))),
      Mapping.nothing,
      Mapping.nothing,
    )

    map.slots.map(&.first).should eq([
      "reasoning", "cache", "service_tier", "verbosity",
      "parallel_tool_calls", "top_p", "seed", "stop",
    ])
    map.slots.map(&.last.kind).should eq([
      Mapping::Kind::Nothing,
      Mapping::Kind::Place,
      Mapping::Kind::Omit,
      Mapping::Kind::Unsupported,
      Mapping::Kind::Send,
      Mapping::Kind::Send,
      Mapping::Kind::Nothing,
      Mapping::Kind::Nothing,
    ])
    # A wire that honours every set option answers `place` for it, and the two
    # walks — what the request sets, and what the map answered — line up slot for
    # slot.
    fields = Fields.new(
      cache: Crig::Completion::Options::CacheRetention::Long,
      top_p: 0.5,
      stop: ["END"],
    )
    answered = OptionMap.new(
      Mapping.of(fields.reasoning) { |_| Mapping.place },
      Mapping.of(fields.cache) { |_| Mapping.place },
      Mapping.of(fields.service_tier) { |_| Mapping.place },
      Mapping.of(fields.verbosity) { |_| Mapping.place },
      Mapping.of(fields.parallel_tool_calls) { |_| Mapping.place },
      Mapping.of(fields.top_p) { |_| Mapping.place },
      Mapping.of(fields.seed) { |_| Mapping.place },
      Mapping.of_stop(fields.stop) { |_| Mapping.place },
    )
    answered.slots.map { |(_, mapping)| !mapping.nothing? }.should eq(fields.set)
  end
end

private def everything_for_test
  Options.new
    .reasoning(Effort::Low)
    .cache(Crig::Completion::Options::CacheRetention::Long)
    .service_tier(Crig::Completion::Options::ServiceTier::Flex)
    .verbosity(Crig::Completion::Options::Verbosity::Low)
    .parallel_tool_calls(true)
    .top_p(0.1)
    .seed(1_u64)
    .stop(["END"])
end
