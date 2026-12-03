require "./support/anthropic_native"

describe "native Anthropic system history" do
  it "stores the core role and text and sends the instruction in the system array" do
    original = Crig::Completion::Message.system("Be helpful.")
    restored = Crig::Completion::Message.from_json(original.to_json)
    restored.role.system?.should be_true
    restored.rag_text.should eq("Be helpful.")
    request = Crig::Completion::Request::CompletionRequest.new(chat_history: [restored, Crig::Completion::Message.user("Hi")], max_tokens: 32)
    AnthropicNative.sent(request)["system"].should eq(JSON.parse(%([{"type":"text","text":"Be helpful."}])))
  end
end
