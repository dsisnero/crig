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
end
