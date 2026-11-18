require "../../../spec_helper"

module Crig::Providers::Gemini
  describe GenerateContentResponse do
    describe "blocked prompt classification (upstream #2500)" do
      {
        "SAFETY"             => {retryable: false, refusal: true},
        "BLOCKLIST"          => {retryable: false, refusal: true},
        "PROHIBITED_CONTENT" => {retryable: false, refusal: true},
        "OTHER"              => {retryable: true, refusal: false},
        "SOMETHING_NEW"      => {retryable: true, refusal: false},
      }.each do |reason, expected|
        it "classifies #{reason} with retryable=#{expected[:retryable]}" do
          response = GenerateContentResponse.from_json(%({"promptFeedback":{"blockReason":"#{reason}"}}))

          error = expect_raises(Crig::ProviderError) do
            response.to_completion_response
          end

          error.retryable?.should eq(expected[:retryable])
          error.kind.provider_response?.should be_true
          (error.provider_response.try(&.refusal?) == true).should eq(expected[:refusal])
          error.provider_response.try(&.code).should eq(reason)
          error.message.not_nil!.should contain("Gemini blocked the prompt: block_reason=#{reason}")
        end
      end

      it "does not treat an unspecified block reason as a block" do
        response = GenerateContentResponse.from_json(%({"promptFeedback":{"blockReason":"BLOCK_REASON_UNSPECIFIED"}}))

        error = expect_raises(Crig::ProviderError) do
          response.to_completion_response
        end

        error.message.not_nil!.should contain("No response candidates in response")
        error.retryable?.should be_false
        error.provider_response.try(&.refusal?).should_not be_true
      end

      it "still reports a plain response error when no block is named" do
        response = GenerateContentResponse.from_json(%({}))

        error = expect_raises(Crig::ProviderError) do
          response.to_completion_response
        end

        error.message.not_nil!.should contain("No response candidates in response")
        error.retryable?.should be_false
      end
    end
  end
end
