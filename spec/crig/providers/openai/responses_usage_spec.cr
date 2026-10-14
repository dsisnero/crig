require "../../../spec_helper"

describe Crig::Providers::OpenAI::ResponsesUsage do
  it "preserves cached and reasoning token details in core usage" do
    usage = Crig::Providers::OpenAI::ResponsesUsage.new(
      input_tokens: 100,
      input_tokens_details: Crig::Providers::OpenAI::ResponsesUsage::InputTokensDetails.new(25),
      output_tokens: 50,
      output_tokens_details: Crig::Providers::OpenAI::ResponsesUsage::OutputTokensDetails.new(15),
      total_tokens: 150,
    ).to_crig_usage

    usage.input_tokens.should eq(100)
    usage.cached_input_tokens.should eq(25)
    usage.output_tokens.should eq(50)
    usage.reasoning_tokens.should eq(15)
    usage.total_tokens.should eq(150)
  end

  it "maps input cache-write tokens to cache-creation input" do
    usage = Crig::Providers::OpenAI::ResponsesUsage.new(
      input_tokens: 100,
      input_tokens_details: Crig::Providers::OpenAI::ResponsesUsage::InputTokensDetails.new(25, 40),
      output_tokens: 50,
      total_tokens: 150,
    ).to_crig_usage

    usage.cached_input_tokens.should eq(25)
    usage.cache_creation_input_tokens.should eq(40)
  end

  it "sums cache-write tokens, preserving a lone value" do
    both = Crig::Providers::OpenAI::ResponsesUsage.new(
      input_tokens: 10,
      input_tokens_details: Crig::Providers::OpenAI::ResponsesUsage::InputTokensDetails.new(1, 3),
      output_tokens: 20,
      total_tokens: 30,
    ) + Crig::Providers::OpenAI::ResponsesUsage.new(
      input_tokens: 3,
      input_tokens_details: Crig::Providers::OpenAI::ResponsesUsage::InputTokensDetails.new(2, 4),
      output_tokens: 5,
      total_tokens: 8,
    )
    both.to_crig_usage.cache_creation_input_tokens.should eq(7)

    lone = Crig::Providers::OpenAI::ResponsesUsage.new(
      input_tokens: 10,
      output_tokens: 20,
      total_tokens: 30,
    ) + Crig::Providers::OpenAI::ResponsesUsage.new(
      input_tokens: 3,
      input_tokens_details: Crig::Providers::OpenAI::ResponsesUsage::InputTokensDetails.new(2, 4),
      output_tokens: 5,
      total_tokens: 8,
    )
    lone.to_crig_usage.cache_creation_input_tokens.should eq(4)
  end

  it "accepts usage payloads without output token details" do
    usage = Crig::Providers::OpenAI::ResponsesUsage.from_json(%({
      "input_tokens":100,"input_tokens_details":{"cached_tokens":25},
      "output_tokens":50,"total_tokens":150
    }))

    usage.output_tokens_details.should be_nil
    normalized = usage.to_crig_usage
    normalized.input_tokens.should eq(100)
    normalized.cached_input_tokens.should eq(25)
    normalized.output_tokens.should eq(50)
    normalized.reasoning_tokens.should eq(0)
    normalized.total_tokens.should eq(150)
  end

  it "keeps right-hand detail records when left-hand usage is sparse" do
    lhs = Crig::Providers::OpenAI::ResponsesUsage.new(input_tokens: 10, output_tokens: 20, total_tokens: 30)
    rhs = Crig::Providers::OpenAI::ResponsesUsage.new(
      input_tokens: 3,
      input_tokens_details: Crig::Providers::OpenAI::ResponsesUsage::InputTokensDetails.new(2),
      output_tokens: 5,
      output_tokens_details: Crig::Providers::OpenAI::ResponsesUsage::OutputTokensDetails.new(4),
      total_tokens: 8,
    )

    usage = (lhs + rhs).to_crig_usage
    usage.input_tokens.should eq(13)
    usage.cached_input_tokens.should eq(2)
    usage.output_tokens.should eq(25)
    usage.reasoning_tokens.should eq(4)
    usage.total_tokens.should eq(38)
  end
end
