require "../../../spec_helper"

# Cohere's usage normalization (upstream `providers/cohere/completion.rs`'s
# `impl From<&Usage> for completion::Usage`, which `streaming.rs`'s terminal
# record reuses): the totals come from `tokens`, never from `billed_units`,
# which exclude cached input and system overhead. A counter Cohere omits stays
# unknown instead of becoming zero, a total needs both halves, and
# `cached_tokens` — a subset of `tokens.input_tokens` — is only reported beside
# the counts it is a subset of.
private alias CohereUsage = Crig::Providers::Cohere::Usage
private alias CohereStreamedRecord = Crig::Providers::Cohere::Streaming::StreamingCompletionResponse

describe "Cohere usage normalization" do
  # upstream `usage_without_token_counts_is_unreported`, one half at a time.
  it "reports the half Cohere sent and leaves the other unknown" do
    mapped = CohereUsage.from_json(%({"tokens":{"output_tokens":5}})).completion_usage

    mapped.input_tokens.should be_nil
    mapped.output_tokens.should eq(5)
    # One count is not a total.
    mapped.total_tokens.should be_nil
  end

  it "reports no counts and no total for an empty token block" do
    mapped = CohereUsage.from_json(%({"tokens":{}})).completion_usage

    mapped.input_tokens.should be_nil
    mapped.output_tokens.should be_nil
    mapped.total_tokens.should be_nil
  end

  it "keeps billed units out of the canonical usage" do
    CohereUsage.from_json(%({"billed_units":{"input_tokens":135,"output_tokens":24}}))
      .completion_usage
      .should eq(Crig::Completion::Usage.new)
  end

  it "reports cached input beside the token block it is a subset of" do
    mapped = CohereUsage.from_json(%({"cached_tokens":112,"tokens":{}})).completion_usage

    mapped.cached_input_tokens.should eq(112)
  end

  it "maps a streamed terminal record the same way" do
    record = CohereStreamedRecord.new(
      CohereUsage.from_json(%({"tokens":{"input_tokens":10}}))
    )

    mapped = record.token_usage.not_nil!
    mapped.input_tokens.should eq(10)
    mapped.output_tokens.should be_nil
    mapped.total_tokens.should be_nil
    mapped.cached_input_tokens.should be_nil
  end

  it "reports no usage for a message-end that carried none" do
    CohereStreamedRecord.new.token_usage.should be_nil
  end
end
