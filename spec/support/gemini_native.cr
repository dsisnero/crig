require "../spec_helper"
require "./gemini_native_history"

module GeminiNative
  alias C = Crig::Completion
  alias G = Crig::Providers::Gemini
  alias O = C::Options
  MODEL = "gemini-3-flash-preview"

  def self.wire(model = MODEL)
    G::GeminiConfig.new("key").completion(model)
  end

  def self.request(options = O::GenerationOptions.new, params = nil, temperature = nil, cap = nil, schema = nil)
    C::Request::CompletionRequest.new(chat_history: [C::Message.user("hi")], options: options, additional_params: params, temperature: temperature, max_tokens: cap, output_schema: schema)
  end

  def self.sent(request = self.request, wire = self.wire)
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
  end

  def self.tool(name = "lookup")
    C::ToolDefinition.new(name, "look up a value", JSON.parse(%({"type":"object","properties":{"q":{"type":"string"}}})))
  end
end

module GeminiNative
  def self.body(request : C::Request::CompletionRequest, model = MODEL)
    sent(request, wire(model))
  end

  # The `contents[0]` object the native encoder writes for `message`. The
  # encoder is asked directly: a turn's history may start with the assistant
  # message under test, which a prepared request refuses.
  def self.content(message : C::Message, model = MODEL) : JSON::Any
    request = C::Request::CompletionRequest.new(chat_history: [message])
    encoded = wire(model).encode(request, Crig::Wire::Mode::Unary)
    body = JSON.parse(String.new(encoded.body.bytes || raise "body"))
    body["contents"][0]
  end
end
