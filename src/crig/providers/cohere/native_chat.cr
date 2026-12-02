require "./wire/chat_document"
require "./wire/chat_decoder"
require "./wire/chat_projection"
require "./wire/native_body"
require "./wire/native_replay_target"

module Crig::Providers::Cohere
  # The native /v2/chat endpoint, with native history and grounding documents.
  class NativeChat
    include JSON::Serializable
    alias Op = Crig::Operation::Completion
    alias Frame = Crig::HttpClient::WireFrame
    include Crig::Wire::Wire
    include Crig::Completion::Options::Mapper
    include Crig::Wire::Document::Reassembling(Crig::HttpClient::WireFrame)
    getter provider : CohereConfig
    getter model : String
    getter? strict_tools : Bool = false

    def initialize(@provider : CohereConfig, @model : String, @strict_tools = false)
    end

    def with_strict_tools : self
      self.class.new(@provider, @model, true)
    end

    def replay_target : Wire::NativeReplayTarget
      Wire::NativeReplayTarget.new(self)
    end

    def describe : Crig::Wire::Descriptor
      Crig::Wire::Descriptor.new(PROVIDER_NAME).model(@model).api("cohere.chat").replay(replay_target)
        .capabilities(Crig::Wire::Capabilities.completion(Crig::Completion::ProviderCapabilities.new.with_native_output_tool_composition(true)))
    end

    def map_options(request : Crig::Completion::Request::CompletionRequest, fields : Crig::Completion::Options::OptionFields) : Crig::Completion::Options::OptionMap
      Wire::NativeOptions.map(@model, request, fields)
    end

    def encode(request : Crig::Operation::Completion::Request, mode : Crig::Wire::Mode) : Crig::Wire::Encoded
      body = Wire::NativeBody.new(self).build(request, mode)
      Crig::Providers::Internal.trace_json(Crig::Providers::Internal::LogTarget::Completions, "Cohere chat request", body)
      Crig::Wire::Encoded.new(@provider.post_request("/v2/chat"), mode.streaming? ? Crig::HttpClient::Framing::Sse : Crig::HttpClient::Framing::Whole,
        route: "/v2/chat", request_id_header: "x-debug-trace-id", projection: Wire::ChatProjection::PROJECT, body: Crig::Wire::Body.new(body.to_slice))
    end

    def decoder : Wire::ChatDecoder
      Wire::ChatDecoder.new
    end

    def reassembler : Crig::Wire::Document::Reassemble(Crig::HttpClient::WireFrame)
      Wire::ChatDocument.new
    end
  end
end
