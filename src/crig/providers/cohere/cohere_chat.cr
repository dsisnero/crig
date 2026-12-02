require "./wire/routed_document"
require "./chat_route"
require "./native_chat"
require "./wire/cohere_decoder"
require "./wire/routed_replay_target"

module Crig::Providers::Cohere
  # Routes complete requests between Cohere's Compatibility and native APIs.
  class CohereChat
    alias Op = Crig::Operation::Completion
    alias Frame = Crig::HttpClient::WireFrame
    include Crig::Wire::Wire
    include Crig::Completion::Options::Mapper
    include Crig::Wire::Document::Reassembling(Crig::HttpClient::WireFrame)
    getter compatibility_api : Crig::Providers::OpenAI::Wire::Chat::ChatWire
    getter native_api : NativeChat
    getter route : ChatRoute

    def initialize(config : CohereConfig, model : String, @route = ChatRoute::Compatibility, strict_tools = false)
      @native_api = NativeChat.new(config, model, strict_tools)
      @compatibility_api = Crig::Providers::OpenAI::OpenAIConfig.with_key(Crig::Providers::OpenAI::Wire::Dialects::COHERE, config.api_key)
        .with_base_url("#{config.base_url}/compatibility/v1").chat(model)
      @compatibility_api = @compatibility_api.with_strict_tools if strict_tools
    end

    def initialize(@compatibility_api : Crig::Providers::OpenAI::Wire::Chat::ChatWire, @native_api : NativeChat, @route : ChatRoute)
    end

    def to_json(json : JSON::Builder) : Nil
      json.object do
        json.field "compatibility_api", @compatibility_api
        json.field "native_api", @native_api
        json.field "route", @route.to_s.downcase
      end
    end

    def self.from_json(string : String) : self
      fields = JSON.parse(string)
      new(Crig::Providers::OpenAI::Wire::Chat::ChatWire.from_json(fields["compatibility_api"].to_json),
        NativeChat.from_json(fields["native_api"].to_json), ChatRoute.from_wire(fields["route"].as_s))
    end

    def model : String
      @native_api.model
    end

    def provider : CohereConfig
      @native_api.provider
    end

    def with_route(route : ChatRoute) : self
      self.class.new(@compatibility_api, @native_api, route)
    end

    def with_strict_tools : self
      self.class.new(@compatibility_api.with_strict_tools, @native_api.with_strict_tools, @route)
    end

    def native_for?(request : Crig::Operation::Completion::Request) : Bool
      @route.native? || (@route.auto? && !request.documents.empty?)
    end

    def replay_target : Wire::RoutedReplayTarget
      Wire::RoutedReplayTarget.new(self)
    end

    def describe : Crig::Wire::Descriptor
      @compatibility_api.describe.replay(replay_target)
    end

    def map_options(request : Crig::Operation::Completion::Request, fields : Crig::Completion::Options::OptionFields) : Crig::Completion::Options::OptionMap
      native_for?(request) ? @native_api.map_options(request, fields) : @compatibility_api.map_options(request, fields)
    end

    def encode(request : Crig::Operation::Completion::Request, mode : Crig::Wire::Mode) : Crig::Wire::Encoded
      native_for?(request) ? @native_api.encode(request, mode) : @compatibility_api.encode(request, mode)
    end

    def decoder : Wire::CohereDecoder
      Wire::CohereDecoder.new(@native_api.decoder, @compatibility_api.decoder)
    end

    def reassembler : Crig::Wire::Document::Reassemble(Crig::HttpClient::WireFrame)
      Wire::RoutedDocument.new(@native_api.reassembler, @compatibility_api.reassembler)
    end
  end
end
