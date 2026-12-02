require "../spec_helper"
require "./wire_stream"

# Drives OpenAI's Responses wire over an event stream, as the model's
# `completion`/`stream` do now: the wire's decoder is the port's one fold.
def responses_wire_request(prompt : String = "probe") : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user(prompt)],
  )
end

def responses_wire_dialect(codex : Bool) : Crig::Providers::OpenAI::Wire::Dialect
  codex ? Crig::Providers::OpenAI::Wire::Dialects::CHATGPT : Crig::Providers::OpenAI::Wire::Dialects::OPENAI
end

def responses_wire_fold(
  events : Array(JSON::Any),
  model : String = "gpt-4o",
  prompt : String = "probe",
  codex : Bool = false,
) : Crig::Completion::CompletionResponse(JSON::Any)
  frames = events.map { |event| Crig::HttpClient::WireFrame.text(event.to_json) }
  wire = Crig::Providers::OpenAI::OpenAIConfig
    .with_key(responses_wire_dialect(codex), "test-key")
    .responses(model)
  Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(frames))
    .call(responses_wire_request(prompt))
end

def responses_wire_items(
  events : Array(JSON::Any),
  model : String = "gpt-4o",
  prompt : String = "probe",
  codex : Bool = false,
) : Tuple(Array(Crig::Streaming::Item(Crig::Streaming::StreamEvent)), Crig::Completion::CompletionResponse(JSON::Any))
  frames = events.map { |event| Crig::HttpClient::WireFrame.text(event.to_json) }
  wire = Crig::Providers::OpenAI::OpenAIConfig
    .with_key(responses_wire_dialect(codex), "test-key")
    .responses(model)
  stream = Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(frames))
    .stream(responses_wire_request(prompt))
  items = [] of Crig::Streaming::Item(Crig::Streaming::StreamEvent)
  stream.each_item { |item| items << item }
  {items, stream.finish}
end
