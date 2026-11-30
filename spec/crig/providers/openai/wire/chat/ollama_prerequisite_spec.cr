require "../../../../../spec_helper"

# The /v1 dialect used by the original Chat history model matrix.
describe "Ollama Chat history prerequisite" do
  it "uses optional bearer auth and refuses native-only ignored parameters" do
    config = Crig::Providers::OpenAI::OpenAIConfig.with_key(Crig::Providers::OpenAI::Wire::Dialects::OLLAMA, "")
    wire = config.chat("kimi-k3")
    request = Crig::Completion::Request::CompletionRequest.new(chat_history: [Crig::Completion::Message.user("hi")])
    payload = wire.encode(Crig::Operation::Completion.new.prepare(request, wire.describe), Crig::Wire::Mode::Unary)
    payload.request.resource.should eq("/v1/chat/completions")
    payload.request.headers.has_key?("Authorization").should be_false
    %w[num_ctx options].each do |key|
      params = JSON::Any.new({key => JSON::Any.new(1_i64)})
      request = Crig::Completion::Request::CompletionRequest.new(chat_history: [Crig::Completion::Message.user("hi")], additional_params: params)
      expect_raises(Crig::EncodeError, /OpenAI-compatible API ignores/) do
        wire.encode(Crig::Operation::Completion.new.prepare(request, wire.describe), Crig::Wire::Mode::Unary)
      end
    end
  end
end
