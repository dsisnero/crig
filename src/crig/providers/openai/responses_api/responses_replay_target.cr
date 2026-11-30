module Crig::Providers::OpenAI
  # Responses' history contract (pinned responses_api/wire.rs::ReplayTarget).
  # The wrapper preserves Responses#provider as the configuration door.
  class ResponsesReplayTarget
    include Crig::Completion::History::ReplayTarget
    alias C = Crig::Completion
    alias H = C::History

    def initialize(@wire : Responses)
    end

    def api : C::Api
      C::Api.new("openai.responses")
    end

    def provider : String
      @wire.provider_name
    end

    def model : String
      @wire.model
    end

    def map_options(request : C::Request::CompletionRequest, fields : C::Options::OptionFields) : C::Options::OptionMap
      @wire.map_options(request, fields)
    end

    def declares_tools?(request : C::Request::CompletionRequest) : Bool
      !@wire.tools.empty? || H.declares_tools?(request)
    end

    def call_id_slot : String?
      "/call_id"
    end

    def identity(item : JSON::Any) : Hash(String, JSON::Any)
      keys = case item["type"]?.try(&.as_s?)
             when "message"                           then %w[type id phase]
             when "reasoning"                         then %w[type id encrypted_content]
             when "function_call", "custom_tool_call" then %w[type id]
             else                                          [] of String
             end
      keys.each_with_object({} of String => JSON::Any) do |key, fields|
        if value = item[key]?
          fields[key] = value
        end
      end
    end

    def needs_next?(item : JSON::Any) : Bool
      item["type"]?.try(&.as_s?) == "reasoning"
    end

    def accepts(model : String) : H::Accepts
      name = model.split('/').last
      images = if @wire.contract.xai?
                 Crig::Catalog::Catalog.reads_images_or("xai", name) { |value| Crig::Providers::XAI.reads_images?(value) }
               else
                 Crig::Catalog::Catalog.reads_images_or("openai", name) { |value| OpenAI.reads_images?(value) }
               end
      lower = model.downcase
      H::Accepts.new(images, false, images, !(lower.starts_with?("o1-mini") || lower.starts_with?("o1-preview")))
    end

    def encodes(_model : String, media : H::Media) : Bool
      file_ids = @wire.provider.dialect.quirks.chat.accepts_file_ids?
      case value = media.value
      in C::Image
        media.place != H::Place::Assistant && !ResponsesMedia.image(value).nil? && (!value.data.kind.file_id? || (file_ids && !@wire.contract.xai?))
      in C::Document
        !ResponsesMedia.document(value).nil? && (file_ids || !value.data.kind.file_id?)
      in C::Audio, C::Video
        false
      end
    end

    def continues_stored?(request : C::Request::CompletionRequest) : Bool
      %w[previous_response_id conversation].any? do |key|
        value = C::Options::Merge.param(self, request, key)
        value && !value.raw.nil?
      end
    end

    def normalize_tool_call_id(id : String, _model : String, _source : C::Origin?) : String
      legal = Crig::Providers::Internal::WireIds.legal_call_id(id, 64).rstrip('_')
      legal.empty? ? Crig::Providers::Internal::WireIds.short_hash(id) : legal
    end
  end
end
