require "./native_options"

module Crig::Providers::Cohere::Wire
  # Native Chat history policy (pinned NativeChat's ReplayTarget implementation).
  class NativeReplayTarget
    include Crig::Completion::History::ReplayTarget
    alias C = Crig::Completion
    alias H = C::History

    def initialize(@wire : Crig::Providers::Cohere::NativeChat)
    end

    def api : C::Api
      C::Api.new("cohere.chat")
    end

    def provider : String
      "cohere"
    end

    def model : String
      @wire.model
    end

    def map_options(request : C::Request::CompletionRequest, fields : C::Options::OptionFields) : C::Options::OptionMap
      @wire.map_options(request, fields)
    end

    def accepts(model : String) : H::Accepts
      images = Crig::Catalog::Catalog.lookup("cohere", model).try(&.input.image?)
      images = Crig::Providers::Cohere.reads_images?(model) if images.nil?
      H::Accepts.new(images, false, false, true)
    end

    def encodes(_model : String, media : H::Media) : Bool
      case value = media.value
      in C::Image
        media.place == H::Place::User && (value.data.kind.url? || (value.data.kind.base64? && !value.media_type.nil?))
      in C::Document
        value.data.kind.string? && value.media_type != C::DocumentMediaType::PDF
      in C::Audio, C::Video then false
      end
    end

    def identity(item : JSON::Any) : Hash(String, JSON::Any)
      Crig::JSONUtils::Lenient.str(item, "type") == "tool_plan" ? {"type" => JSON::Any.new("tool_plan")} : {} of String => JSON::Any
    end

    def call_id_slot : String?
      "/id"
    end

    def takes_documents? : Bool
      true
    end

    def sends_alone?(block : C::AssistantContent) : Bool
      case block.kind
      in .text? then block.text.try { |text| !text.text.empty? } || false
      in .reasoning?
        ids = Crig::Providers::Internal::WireIds.for_target(([] of C::Message), self, model)
        replay = block.replay(self, ids)
        kind = replay.item.try { |item| Crig::JSONUtils::Lenient.str(item, "type") } || replay.identity["type"]?.try(&.as_s?)
        kind != "tool_plan" && (block.reasoning.try { |reasoning| !reasoning.text.empty? } || false)
      in .opaque?    then block.opaque.try(&.item.as_h?).try(&.has_key?("type")) || false
      in .tool_call? then true
      in .image?     then false
      end
    end
  end
end
