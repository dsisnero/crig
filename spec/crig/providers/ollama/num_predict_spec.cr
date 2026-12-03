require "../../../support/ollama_native"

describe "Ollama num_predict on the native wire" do
  it "maps max_tokens and temperature inside options" do
    request = Crig::Completion::Request::CompletionRequest.new(chat_history: [Crig::Completion::Message.user("hello")], max_tokens: 1024_i64, temperature: 0.7)
    body = OllamaNative.sent(request)
    body.as_h.has_key?("max_tokens").should be_false
    body.as_h.has_key?("temperature").should be_false
    body["options"].should eq(JSON.parse(%({"num_predict":1024,"temperature":0.7})))
  end

  it "omits unset options instead of serializing null temperature" do
    OllamaNative.sent.as_h.has_key?("options").should be_false
  end

  it "lets raw num_predict override max_tokens" do
    request = Crig::Completion::Request::CompletionRequest.new(chat_history: [Crig::Completion::Message.user("hello")], max_tokens: 1024_i64, additional_params: JSON.parse(%({"num_predict":42})))
    OllamaNative.sent(request)["options"]["num_predict"].as_i.should eq(42)
  end
end
