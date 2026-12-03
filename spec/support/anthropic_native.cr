require "../spec_helper"
require "./messages_native_history"

# Actual prepared Messages encoding shared by the public-adoption originals.
module AnthropicNative
  alias C = Crig::Completion
  alias A = Crig::Providers::Anthropic
  alias O = C::Options
  MODEL = "claude-sonnet-4-6"

  def self.wire(model = MODEL, dialect = A::Wire::Dialects::ANTHROPIC)
    A::AnthropicConfig.with_key(dialect, "key").completion(model)
  end

  def self.request(options = O::GenerationOptions.new, params = nil, schema = nil, temperature = nil, tools = [] of C::ToolDefinition, choice = nil, cap = 2048_i64)
    C::Request::CompletionRequest.new(chat_history: [C::Message.user("Answer the question")], max_tokens: cap,
      options: options, additional_params: params, output_schema: schema, temperature: temperature, tools: tools, tool_choice: choice)
  end

  def self.sent(request = self.request, wire = self.wire, streaming = false)
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    encoded = wire.encode(prepared, streaming ? Crig::Wire::Mode::Streaming : Crig::Wire::Mode::Unary)
    JSON.parse(String.new(encoded.body.bytes || raise "body"))
  end

  def self.tool(name = "lookup")
    C::ToolDefinition.new(name, "Look a word up.", JSON.parse(%({"type":"object","properties":{}})))
  end

  def self.schema
    JSON.parse(%({"type":"object","properties":{"answer":{"type":"string"}}}))
  end

  def self.decode(content : Array(JSON::Any), reason = "end_turn", extras = JSON.parse("{}"), wire = self.wire)
    MessagesNativeHistory.decode([MessagesNativeHistory.whole(content, reason, extras)], false, wire)
  end
end

module AnthropicNative
  # Retarget existing request assertions to the actual prepared encoder.
  def self.body(model : String, request : C::Request::CompletionRequest, prompt_caching = false, strict_tools = false, static_prefix_cache_ttl : A::CacheTtl? = nil)
    wire = self.wire(model)
    wire = wire.with_prompt_caching if prompt_caching
    wire = wire.with_strict_tools if strict_tools
    wire = wire.with_static_prefix_cache_ttl(static_prefix_cache_ttl) if static_prefix_cache_ttl
    sent(request, wire)
  end
end
