require "../../../spec_helper"

# The wire's own usage reader (`ResponsesNative.usage`, pinned
# `responses_api/streaming.rs`): the reply's counters, its cache split and its
# reasoning count are read leniently, and a detail object that is absent leaves
# the counter unknown.
private def responses_usage_of(usage : String) : Crig::Completion::Usage
  Crig::Providers::OpenAI::ResponsesNative.usage(JSON.parse(usage))
end

describe "OpenAI Responses usage" do
  it "preserves cached and reasoning token details in core usage" do
    usage = responses_usage_of(%({
      "input_tokens":100,"input_tokens_details":{"cached_tokens":25},
      "output_tokens":50,"output_tokens_details":{"reasoning_tokens":15},
      "total_tokens":150
    }))

    usage.input_tokens.should eq(100)
    usage.cached_input_tokens.should eq(25)
    usage.output_tokens.should eq(50)
    usage.reasoning_tokens.should eq(15)
    usage.total_tokens.should eq(150)
  end

  it "maps input cache-write tokens to cache-creation input" do
    usage = responses_usage_of(%({
      "input_tokens":100,"input_tokens_details":{"cached_tokens":25,"cache_write_tokens":40},
      "output_tokens":50,"total_tokens":150
    }))

    usage.cached_input_tokens.should eq(25)
    usage.cache_creation_input_tokens.should eq(40)
  end

  it "accepts usage payloads without output token details" do
    usage = responses_usage_of(%({
      "input_tokens":100,"input_tokens_details":{"cached_tokens":25},
      "output_tokens":50,"total_tokens":150
    }))

    usage.input_tokens.should eq(100)
    usage.cached_input_tokens.should eq(25)
    usage.output_tokens.should eq(50)
    # A detail object the reply does not carry leaves the counter unknown.
    usage.reasoning_tokens.should be_nil
    usage.total_tokens.should eq(150)
  end

  it "reads the provider's cost and its absence" do
    priced = responses_usage_of(%({"input_tokens":1,"output_tokens":1,"total_tokens":2,"cost_in_usd_ticks":2500000000}))
    priced.cost.not_nil!.total.should eq(0.25)

    unpriced = responses_usage_of(%({"input_tokens":1,"output_tokens":1,"total_tokens":2}))
    unpriced.cost.should be_nil
  end
end
