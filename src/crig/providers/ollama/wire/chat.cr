require "./chat_document"
require "./chat_decoder"
require "./chat_options"
require "./chat_target"
require "./chat_body"
require "./chat_projection"

module Crig::Providers::Ollama::Wire
  # Native /api/chat, with one prepared body and indexed decoder for both modes.
  class Chat
    include Crig::Wire::Wire
    include Crig::Completion::Options::Mapper
    alias Op = Crig::Operation::Completion
    alias Frame = Crig::HttpClient::WireFrame
    include Crig::Wire::Document::Reassembling(Frame)
    getter provider : OllamaConfig
    getter model : String

    def initialize(@provider : OllamaConfig, @model : String)
    end

    def to_json(json : JSON::Builder) : Nil
      json.object do
        json.field "provider", @provider
        json.field "model", @model
      end
    end

    def self.from_json(string : String) : self
      value = JSON.parse(string)
      new(OllamaConfig.from_json(value["provider"].to_json), value["model"].as_s)
    end

    def replay_target : ChatTarget
      ChatTarget.new(self)
    end

    def describe : Crig::Wire::Descriptor
      Crig::Wire::Descriptor.new(PROVIDER_NAME).model(@model).api("ollama.chat").replay(replay_target)
        .capabilities(Crig::Wire::Capabilities.completion(Crig::Completion::ProviderCapabilities.new.with_native_output_tool_composition(true)))
    end

    def map_options(request : Op::Request, fields : Crig::Completion::Options::OptionFields) : Crig::Completion::Options::OptionMap
      ChatOptions.map(fields)
    end

    def encode(request : Op::Request, mode : Crig::Wire::Mode) : Crig::Wire::Encoded
      body = ChatBody.new(self).build(request, mode)
      target = mode.streaming? ? Crig::Providers::Internal::LogTarget::Streaming : Crig::Providers::Internal::LogTarget::Completions
      Crig::Providers::Internal.trace_json(target, "Ollama chat request", body)
      Crig::Wire::Encoded.new(@provider.request("POST", "/api/chat"), mode.streaming? ? Crig::HttpClient::Framing::Ndjson : Crig::HttpClient::Framing::Whole,
        route: "/api/chat", projection: ChatProjection::PROJECT, body: Crig::Wire::Body.new(body.to_slice))
    end

    def decoder : ChatDecoder
      ChatDecoder.new
    end

    def reassembler : Crig::Wire::Document::Reassemble(Frame)
      ChatDocument.new
    end
  end
end
