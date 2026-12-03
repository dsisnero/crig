require "./support/anthropic_native"
require "./spec_helper"

describe "Message::System exhaustive case coverage" do
  it "gemini completion raises error for System messages" do
    msg = Crig::Completion::Message.system("instruction")
    error = expect_raises(Crig::EncodeError, /System messages/) do
      Crig::Providers::Gemini::Content.from_message(msg)
    end

    error.provider_error.kind.request?.should be_true
  end

  it "anthropic converts System messages to Anthropic Content" do
    msg = Crig::Completion::Message.system("Be helpful.")
    system, remaining = Crig::Providers::Anthropic::Wire::MessagesHistory.split([msg], false)
    system.should eq(JSON.parse(%([{"type":"text","text":"Be helpful."}])).as_a)
    remaining.should be_empty
  end
end
