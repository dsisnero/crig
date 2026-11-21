require "../../../spec_helper"

module Crig::Providers::Gemini
  describe "Gemini blocked-prompt classification (upstream #2500)" do
    {
      "SAFETY"             => {retryable: false, refusal: true},
      "BLOCKLIST"          => {retryable: false, refusal: true},
      "PROHIBITED_CONTENT" => {retryable: false, refusal: true},
      "OTHER"              => {retryable: true, refusal: false},
      "SOMETHING_NEW"      => {retryable: true, refusal: false},
    }.each do |reason, expected|
      it "classifies #{reason} with retryable=#{expected[:retryable]}" do
        error = expect_raises(Crig::ProviderError) do
          gemini_unary(%({"promptFeedback":{"blockReason":"#{reason}"}}))
        end

        error.retryable?.should eq(expected[:retryable])
        error.kind.provider_response?.should be_true
        (error.provider_response.try(&.refusal?) == true).should eq(expected[:refusal])
        error.provider_response.try(&.code).should eq(reason)
        error.message.not_nil!.should contain("Gemini blocked the prompt: block_reason=#{reason}")
      end
    end

    it "carries the safety ratings that explain the block" do
      error = expect_raises(Crig::ProviderError) do
        gemini_unary(%({"promptFeedback":{"blockReason":"PROHIBITED_CONTENT","safetyRatings":[{"category":"HARM_CATEGORY_DANGEROUS_CONTENT","probability":"HIGH"}]},"usageMetadata":{"promptTokenCount":12,"totalTokenCount":12}}))
      end

      message = error.message.not_nil!
      message.should contain("PROHIBITED_CONTENT")
      message.should contain("HARM_CATEGORY_DANGEROUS_CONTENT")
      message.should contain("HIGH")
    end

    it "does not treat an unspecified block reason as a block" do
      # No block named, no candidate, no finish reason: the reply did not end.
      error = expect_raises(Crig::ProviderError) do
        gemini_unary(%({"promptFeedback":{"blockReason":"BLOCK_REASON_UNSPECIFIED"}}))
      end

      error.truncated?.should be_true
      error.provider_response.try(&.refusal?).should_not be_true
    end

    it "still reports a truncation when no block is named" do
      error = expect_raises(Crig::ProviderError) do
        gemini_unary(%({}))
      end

      error.truncated?.should be_true
      # A reply that stopped before the provider ended it is worth another
      # attempt.
      error.retryable?.should be_true
    end
  end
end
