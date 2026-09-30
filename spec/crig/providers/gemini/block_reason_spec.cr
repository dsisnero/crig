require "../../../spec_helper"

describe Crig::Providers::Gemini::PromptFeedback do
  it "preserves an unknown Gemini block reason verbatim" do
    feedback = Crig::Providers::Gemini::PromptFeedback.from_json(%({
      "blockReason":"BLOCK_REASON_FUTURE"
    }))

    reason = feedback.block_reason.not_nil!
    reason.unknown?.should be_true
    reason.raw.should eq("BLOCK_REASON_FUTURE")
    reason.to_json.should eq(%("BLOCK_REASON_FUTURE"))
  end
end
