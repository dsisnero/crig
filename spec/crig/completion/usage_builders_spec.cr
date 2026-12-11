require "../../spec_helper"

# Usage's token builders (upstream `impl Usage` in `completion/request.rs`): each
# sets, or with nil clears, one counter on a copy, keeping every other counter
# and the cost.
private alias Usage = Crig::Completion::Usage

describe Crig::Completion::Usage do
  it "sets one counter on a copy, keeping the others and the cost" do
    original = Usage.new(
      input_tokens: 1,
      output_tokens: 2,
      total_tokens: 3,
      cost: Crig::Completion::Cost.new(0.5),
    )

    updated = original.output_tokens(20)

    updated.output_tokens.should eq(20)
    updated.input_tokens.should eq(1)
    updated.total_tokens.should eq(3)
    updated.cost.try(&.total).should eq(0.5)
    # A builder leaves the value it was called on alone.
    original.output_tokens.should eq(2)
  end

  it "has one builder per token counter" do
    usage = Usage.new

    usage.input_tokens(1).input_tokens.should eq(1)
    usage.total_tokens(2).total_tokens.should eq(2)
    usage.cached_input_tokens(3).cached_input_tokens.should eq(3)
    usage.cache_creation_input_tokens(4).cache_creation_input_tokens.should eq(4)
    usage.reasoning_tokens(5).reasoning_tokens.should eq(5)
    usage.tool_use_prompt_tokens(6).tool_use_prompt_tokens.should eq(6)
  end

  it "clears a counter with nil" do
    usage = Usage.new(input_tokens: 7)

    usage.input_tokens(nil).input_tokens.should be_nil
  end
end
