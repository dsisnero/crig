require "../../spec_helper"

# An attempt's usage snapshot (upstream `observe::adapter::AdapterUsage`, #2502):
# six counters that may overlap, absent when the provider said nothing, and the
# wire form serde's `Option<u64>` gives — an integer or null, never a string.
private alias AdapterUsage = Crig::Observe::AdapterUsage
private alias AdapterEvent = Crig::Observe::AdapterEvent

describe AdapterUsage do
  it "writes every counter, null where the provider said nothing" do
    AdapterUsage.new(input_tokens: 3_u64).to_json.should eq(
      %({"input_tokens":3,"output_tokens":null,"total_tokens":null,) +
      %("cached_input_tokens":null,"reasoning_tokens":null,"tool_input_tokens":null}),
    )
  end

  it "round-trips a full-width count exactly" do
    # A count past the signed range is still one `u64` token, as upstream's
    # `Option<u64>` holds it.
    usage = AdapterUsage.new(input_tokens: UInt64::MAX, output_tokens: 0_u64)

    restored = AdapterUsage.from_json(usage.to_json)
    restored.should eq(usage)
    restored.input_tokens.should eq(UInt64::MAX)
    # A reported zero is a zero, not an unknown.
    restored.output_tokens.should eq(0_u64)
  end

  it "reads an event's usage back through the same rule" do
    usage = AdapterUsage.new(total_tokens: 9_u64)

    restored = AdapterEvent.from_json(AdapterEvent.usage(usage).to_json)
    restored.usage.should eq(usage)
  end

  it "refuses a count that is not an integer token" do
    # The pin's derive rejects each of these; a trace that holds one is not a
    # trace rig wrote. The stdlib derive reports the field it could not read.
    [%({"input_tokens":"11"}), %({"input_tokens":11.5}), %({"input_tokens":-1})].each do |json|
      error = expect_raises(JSON::SerializableError) { AdapterUsage.from_json(json) }
      error.message.not_nil!.should contain("input_tokens")
    end
  end

  it "ignores a field it does not know" do
    AdapterUsage.from_json(%({"input_tokens":1,"future_counter":2})).input_tokens.should eq(1)
  end
end
