require "./support/gemini_native"
require "./support/anthropic_native"
require "./spec_helper"

describe "Message::System exhaustive case coverage" do
  it "gemini hoists System messages into the native instruction" do
    request = GeminiNative.request
    request.chat_history.unshift(Crig::Completion::Message.system("instruction"))
    GeminiNative.sent(request)["systemInstruction"]["parts"][0]["text"].as_s.should eq("instruction")
  end

  it "anthropic converts System messages to Anthropic Content" do
    msg = Crig::Completion::Message.system("Be helpful.")
    system, remaining = Crig::Providers::Anthropic::Wire::MessagesHistory.split([msg], false)
    system.should eq(JSON.parse(%([{"type":"text","text":"Be helpful."}])).as_a)
    remaining.should be_empty
  end
end
