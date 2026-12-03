require "../../support/ollama_native"

describe "Ollama native think parameters" do
  it "omits an unset raw think and preserves bool and string values exactly" do
    OllamaNative.sent.as_h.has_key?("think").should be_false
    [JSON.parse("true"), JSON.parse("false"), JSON::Any.new("max")].each do |value|
      request = Crig::Completion::Request::CompletionRequest.new(chat_history: [Crig::Completion::Message.user("hello")], additional_params: JSON::Any.new({"think" => value}))
      OllamaNative.sent(request)["think"].should eq(value)
    end
  end
end
