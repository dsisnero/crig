require "../../../spec_helper"

describe "Gemini blocked replies" do
  it "reports a blocked prompt without proto3 default response fields" do
    # A blocked prompt is a successful document holding only `promptFeedback`:
    # it carries no candidate, and the wire reports the provider's own refusal.
    expect_raises(Crig::ProviderError, /Gemini blocked the prompt: block_reason=SAFETY/) do
      gemini_unary(%({"promptFeedback":{"blockReason":"SAFETY"}}))
    end
  end
end
