require "../spec_helper"

# A Chat Completions stream wire over the v0.43 driver (upstream
# `providers::openai::wire::chat`): it encodes a minimal request and decodes
# the dialect's chunks with the production stream decoder, so the upstream
# hard-case cells exercise the real state machine.
class OpenAIChatStreamWire
  include Crig::Wire::Wire

  alias Op = Crig::Operation::Completion
  alias Frame = Crig::HttpClient::WireFrame

  include Crig::Wire::Document::Reassembling(Frame)

  # The dialect's own document, as the production wire names it, so a reply
  # folded through this spec wire carries the body its frames rebuild.
  def reassembler : Crig::Wire::Document::Reassemble(Frame)
    Crig::Providers::OpenAI::Wire::Chat::ChatDocument.new(@quirks)
  end

  alias Payload = Crig::Wire::Encoded

  def initialize(
    @quirks : Crig::Providers::OpenAI::Wire::Chat::Quirks = Crig::Providers::OpenAI::Wire::Chat::Quirks.openai,
    @name : String = "openai",
  )
  end

  def describe : Crig::Wire::Descriptor
    Crig::Wire::Descriptor.new(@name).model("gpt-4.1-nano")
  end

  def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
    framing = mode.unary? ? Crig::HttpClient::Framing::Whole : Crig::HttpClient::Framing::Sse
    Crig::Wire::Encoded.new(
      HTTP::Request.new("POST", "https://chat.invalid/v1/chat/completions"),
      framing,
    )
  end

  def decoder : Crig::Wire::Decoder(Op, Crig::Providers::OpenAI::Wire::Chat::ChatEvent, Frame, Crig::Providers::OpenAI::Wire::Chat::Writer)
    Crig::Providers::OpenAI::Wire::Chat::StreamDecoder.new(@name, @quirks)
  end
end

# One `chat.completion.chunk` frame with `delta` as raw JSON.
def chat_chunk(delta_json : String, finish : String? = nil, native_finish : String? = nil) : String
  finish_json = finish.nil? ? "null" : finish.to_json
  native_json = native_finish.nil? ? "" : %(,"native_finish_reason":#{native_finish.to_json})
  %({"id":"chatcmpl-hard","object":"chat.completion.chunk","created":1,) +
    %("model":"gpt-4.1-nano","choices":[{"index":0,) +
    %("delta":#{delta_json},"finish_reason":#{finish_json}#{native_json}}]})
end

# A `tool_calls` fragment; an absent field is the wire's `null`.
def chat_call(
  index : Int32,
  id : String?,
  name : String?,
  arguments : String?,
) : String
  id_json = id.nil? ? "null" : id.to_json
  name_json = name.nil? ? "null" : name.to_json
  arguments_json = arguments.nil? ? "null" : arguments.to_json
  chat_chunk(
    %({"tool_calls":[{"index":#{index},"id":#{id_json},"type":"function",) +
    %("function":{"name":#{name_json},"arguments":#{arguments_json}}}]}),
  )
end

def chat_text(text : String) : String
  chat_chunk(%({"content":#{text.to_json}}))
end

def chat_finish(reason : String, native : String? = nil) : String
  chat_chunk("{}", reason, native)
end

# A reasoning signature detail, as OpenRouter forwards its upstream's.
def chat_signature(signature : String) : String
  chat_chunk(
    %({"reasoning_details":[{"type":"reasoning.text","text":"",) +
    %("signature":#{signature.to_json},"index":0}]}),
  )
end

# A whole encrypted-reasoning detail.
def chat_encrypted_reasoning(data : String) : String
  chat_chunk(
    %({"reasoning_details":[{"type":"reasoning.encrypted",) +
    %("data":#{data.to_json},"index":0}]}),
  )
end

CHAT_DONE = "[DONE]"

# Stream `chunks` through the wire: the resulting stream, unread.
def chat_stream(
  chunks : Array(String),
  quirks : Crig::Providers::OpenAI::Wire::Chat::Quirks = Crig::Providers::OpenAI::Wire::Chat::Quirks.openai,
  name : String = "openai",
)
  transport = WireSpecStreamTransport.new(chunks.map { |chunk| Crig::HttpClient::WireFrame.text(chunk) })
  Crig::Driver::Model.new(OpenAIChatStreamWire.new(quirks, name), transport).stream(
    Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("hard case")],
    )
  )
end

# A terminator chunk carrying the turn's usage, as the dialects that report it
# stream it.
def chat_usage_chunk(finish : String, usage_json : String) : String
  %({"id":"chatcmpl-hard","object":"chat.completion.chunk","created":1,) +
    %("model":"gpt-4.1-nano","choices":[{"index":0,"delta":{},"finish_reason":#{finish.to_json}}],) +
    %("usage":#{usage_json}})
end

# Call `body` as one unary reply through the same wire, so the unary and
# streamed shapes of a turn are folded by one decoder state machine.
def chat_unary(
  body : String,
  quirks : Crig::Providers::OpenAI::Wire::Chat::Quirks = Crig::Providers::OpenAI::Wire::Chat::Quirks.openai,
  name : String = "openai",
) : Crig::Completion::CompletionResponse(JSON::Any)
  transport = WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(body)])
  Crig::Driver::Model.new(OpenAIChatStreamWire.new(quirks, name), transport).call(
    Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("unary")],
    )
  )
end

# The calls a folded reply carries.
def chat_calls(response : Crig::Completion::CompletionResponse(JSON::Any)) : Array(Crig::Completion::ToolCall)
  response.choice.compact_map { |part| part.kind.tool_call? ? part.tool_call : nil }
end

def chat_provider_ids(response : Crig::Completion::CompletionResponse(JSON::Any)) : Array(String?)
  chat_calls(response).map { |call| call.provider.try(&.call_id) }
end

# The reasoning parts a folded reply carries, as `{kind, text}` entries.
def chat_reasoning(response : Crig::Completion::CompletionResponse(JSON::Any)) : Array(Crig::Completion::Reasoning)
  response.choice.compact_map { |part| part.kind.reasoning? ? part.reasoning : nil }
end

# The `{text, signature}` of every reasoning text entry the reply carries.
def chat_reasoning_texts(response : Crig::Completion::CompletionResponse(JSON::Any)) : Array(Tuple(String, String?))
  chat_reasoning(response).flat_map do |reasoning|
    reasoning.content.compact_map do |entry|
      {entry.text || "", entry.signature} if entry.kind.text?
    end
  end
end
