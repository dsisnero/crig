require "../../../spec_helper"

describe Crig::Providers::Gemini::GenerateContentResponse do
  it "deserializes a blocked prompt without proto3 default response fields" do
    response = Crig::Providers::Gemini::GenerateContentResponse.from_json(%({
      "promptFeedback":{"blockReason":"SAFETY"}
    }))

    response.response_id.should be_empty
    response.candidates.should be_empty
    expect_raises(Crig::ProviderError, /Gemini blocked the prompt: block_reason=SAFETY/) do
      gemini_unary(%({"promptFeedback":{"blockReason":"SAFETY"}}))
    end
  end
end
