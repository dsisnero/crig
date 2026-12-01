module Crig::Providers::Gemini::Wire
  # Native history policy of the REST GenerateContent endpoint.
  class GenerateContentReplayTarget
    include Crig::Completion::History::ReplayTarget
    alias C = Crig::Completion
    alias H = C::History

    def initialize(@wire : GenerateContent)
    end

    def api : C::Api
      C::Api.new("gemini.generate_content")
    end

    def provider : String
      Gemini::PROVIDER_NAME
    end

    def model : String
      @wire.model
    end

    def map_options(request : C::Request::CompletionRequest, fields : C::Options::OptionFields) : C::Options::OptionMap
      @wire.map_options(request, fields)
    end

    def self.major(model : String) : UInt32?
      name = model.downcase.lchop("models/")
      return unless name.starts_with?("gemini-")
      rest = name.lchop("gemini-").lchop("live-")
      rest[/\A[0-9]*/].to_u32? || UInt32::MAX
    end

    def self.takes_ids?(model : String) : Bool
      model = model.downcase
      model.starts_with?("claude-") || model.starts_with?("gpt-oss-") || (major(model).try { |version| version >= 3 } || false)
    end

    def accepts(model : String) : H::Accepts
      H::Accepts.new(tool_result_images: self.class.major(model).try { |version| version >= 3 } != false)
    end

    def encodes(_model : String, media : H::Media) : Bool
      case value = media.value
      in C::Image then image?(value, media.place)
      in C::Audio
        !value.media_type.nil? && (value.data.kind.url? || value.data.kind.base64?)
      in C::Video
        (value.data.kind.url? && (value.data.string_value || "").starts_with?("https://www.youtube.com")) ||
          (!value.media_type.nil? && (value.data.kind.url? || value.data.kind.base64?))
      in C::Document then document?(value)
      end
    end

    private def image?(image : C::Image, place : H::Place?) : Bool
      types = [C::ImageMediaType::JPEG, C::ImageMediaType::PNG, C::ImageMediaType::WEBP]
      types.concat([C::ImageMediaType::HEIC, C::ImageMediaType::HEIF]) unless place == H::Place::ToolResult
      types.includes?(image.media_type) && (image.data.kind.base64? || image.data.kind.string? || (image.data.kind.url? && place != H::Place::ToolResult))
    end

    private def document?(document : C::Document) : Bool
      !document.media_type.nil? && (document.data.kind.url? || document.data.kind.string? || (document.data.kind.base64? && document.media_type == C::DocumentMediaType::PDF))
    end

    def normalize_tool_call_id(id : String, model : String, _source : C::Origin?) : String
      self.class.takes_ids?(model) ? Crig::Providers::Internal::WireIds.legal_call_id(id, 64) : id
    end

    def later_system(_model : String) : H::LaterSystem
      H::LaterSystem::Leading
    end

    def call_id_slot : String?
      "/functionCall/id"
    end

    def declares_tools?(request : C::Request::CompletionRequest) : Bool
      return true if @wire.cached_content || !request.tools.empty?
      tools = C::Options::Merge.param(self, request, "tools")
      return true if tools && (tools.as_a?.try(&.empty?) == false || (!tools.raw.nil? && tools.as_a?.nil?))
      %w[cachedContent cached_content].any? { |key| C::Options::Merge.param(self, request, key).try { |value| !value.raw.nil? } || false }
    end
  end
end
