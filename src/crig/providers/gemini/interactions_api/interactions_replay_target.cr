require "../wire/generate_content_replay_target"

module Crig::Providers::Gemini::Interactions
  # Native policy shared by create and read wires; only create continues storage.
  class InteractionsReplayTarget
    include Crig::Completion::History::ReplayTarget
    alias C = Crig::Completion
    alias H = C::History

    def initialize(@wire : Wire::Interactions | Wire::InteractionResume)
    end

    def api : C::Api
      C::Api.new("gemini.interactions")
    end

    def provider : String
      Gemini::PROVIDER_NAME
    end

    def model : String
      wire = @wire
      wire.is_a?(Wire::Interactions) ? wire.model : ""
    end

    def map_options(request : C::Request::CompletionRequest, fields : C::Options::OptionFields) : C::Options::OptionMap
      @wire.map_options(request, fields)
    end

    def accepts(model : String) : H::Accepts
      H::Accepts.new(tool_result_images: Gemini::Wire::GenerateContentReplayTarget.major(model).try { |version| version >= 3 } != false)
    end

    def encodes(_model : String, media : H::Media) : Bool
      value = media.value
      carried = value.data.kind.url? || value.data.kind.base64? || value.data.kind.string?
      case value
      in C::Image
        types = [C::ImageMediaType::JPEG, C::ImageMediaType::PNG, C::ImageMediaType::WEBP]
        types.concat([C::ImageMediaType::HEIC, C::ImageMediaType::HEIF]) unless media.place == H::Place::ToolResult
        types.includes?(value.media_type) && carried
      in C::Audio, C::Video then !value.media_type.nil? && carried
      in C::Document
        !value.media_type.nil? && (value.media_type == C::DocumentMediaType::PDF ? carried : value.data.kind.string?)
      end
    end

    def continues_stored?(request : C::Request::CompletionRequest) : Bool
      @wire.is_a?(Wire::Interactions) && (C::Options::Merge.param(self, request, "previous_interaction_id").try { |id| !id.raw.nil? } || false)
    end

    def normalize_tool_call_id(id : String, _model : String, _source : C::Origin?) : String
      Crig::Providers::Internal::WireIds.legal_call_id(id, 64)
    end

    def later_system(_model : String) : H::LaterSystem
      H::LaterSystem::Leading
    end

    def call_id_slot : String?
      "/id"
    end

    def identity(item : JSON::Any) : Hash(String, JSON::Any)
      id = item.as_h?.try(&.["id"]?)
      id && @wire.is_a?(Wire::Interactions) ? {"id" => id} : {} of String => JSON::Any
    end
  end
end
