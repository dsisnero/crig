# The body the configured Chat wire sends for `request` (upstream
# `wire::Chat::encode`): a spec asserts what actually travels, not a typed
# builder's intermediate state.
def openai_chat_body(
  model : String,
  request : Crig::Completion::Request::CompletionRequest,
  quirks : Crig::Providers::OpenAI::Wire::Chat::Quirks = Crig::Providers::OpenAI::Wire::Chat::Quirks.openai,
  provider : String = "openai",
) : JSON::Any
  wire = chat_wire_config(provider: provider, quirks: quirks).chat(model)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  bytes = wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "a chat request body is bytes"
  JSON.parse(String.new(bytes))
end
