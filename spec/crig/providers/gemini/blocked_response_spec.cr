require "../../../spec_helper"

describe Crig::Providers::Gemini::GenerateContentResponse do
  it "deserializes a blocked prompt without proto3 default response fields" do
    response = Crig::Providers::Gemini::GenerateContentResponse.from_json(%({
      "promptFeedback":{"blockReason":"SAFETY"}
    }))

    response.response_id.should be_empty
    response.candidates.should be_empty
    expect_raises(Crig::Completion::CompletionError, /Gemini blocked the prompt: block_reason=SAFETY/) do
      response.to_completion_response
    end
  end
end
