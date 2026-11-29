module Crig::Providers::OpenAI::Wire::Chat
  # The Chat history policy of an adopted dialect. Upstream implements one
  # `ReplayTarget` for every `Chat`, and the rules it states differ by dialect:
  # Azure shares OpenAI's image/video rule but keeps whole call ids. The wrapper
  # keeps ChatWire#provider as the existing configuration door.
  class ReplayTarget
    include Crig::Completion::History::ReplayTarget
    alias C = Crig::Completion
    alias H = C::History

    def initialize(@wire : ChatWire)
    end

    def api : C::Api
      C::Api.new("openai.chat")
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

    # OpenAI's documented model rule (upstream `openai::reads_images`), which
    # Azure reads too: upstream's `image_rule` maps `azure.openai` to the same
    # vendor and rule.
    def accepts(model : String) : H::Accepts
      images = Crig::Catalog::Catalog.reads_images_or("openai", model) { |name| reads_images?(name) }
      H::Accepts.new(images, false, images && @wire.quirks.supports_image_tool_results?, @wire.quirks.supports_tools?)
    end

    private def reads_images?(model : String) : Bool
      name = model.downcase
      text_only = %w[gpt-3.5 gpt-4-32k gpt-4-0125-preview gpt-4-1106-preview gpt-4-turbo-preview o1-mini o1-preview o3-mini gpt-5.3-codex-spark]
      !%w[gpt-4 gpt-4-0613 gpt-4-0314].includes?(name) && text_only.none? { |prefix| name.starts_with?(prefix) }
    end

    def encodes(model : String, media : H::Media) : Bool
      case value = media.value
      in C::Image
        media.place != H::Place::Assistant && (value.data.kind.url? || (value.data.kind.base64? && !value.media_type.nil?))
      in C::Audio
        value.data.kind.base64?
      in C::Video
        false
      in C::Document
        case value.data.kind
        in .string?                then value.media_type != C::DocumentMediaType::PDF
        in .file_id?               then @wire.quirks.accepts_file_ids?
        in .base64?                then value.media_type == C::DocumentMediaType::PDF
        in .url?, .raw?, .unknown? then false
        end
      end
    end

    def normalize_tool_call_id(id : String, model : String, source : C::Origin?) : String
      pair = id.split('|', 2)
      if pair.size == 2
        call = Crig::Providers::Internal::WireIds.legal_call_id(pair[0], Int32::MAX)
        item = Crig::Providers::Internal::WireIds.legal_call_id(pair[1], Int32::MAX)
        combined = item.empty? ? call : "#{call}_#{item}"
        return combined if combined.bytesize <= 40
        hash = Crig::Providers::Internal::WireIds.short_hash(id).chars.first(8).join
        return "#{call.chars.first(Math.max(40 - hash.size - 1, 1)).join}_#{hash}"
      end
      # Only OpenAI's own dialect cuts a whole id to 40; Azure (and every other
      # dialect that adopts this policy) keeps it.
      truncates_call_ids? ? id.chars.first(40).join : id
    end

    # Whether this dialect cuts a non-composite call id to 40 characters.
    private def truncates_call_ids? : Bool
      provider == Crig::Providers::OpenAI::Wire::Dialects::OPENAI.name
    end

    def identity(item : JSON::Any) : Hash(String, JSON::Any)
      item = item.as_h? || return {} of String => JSON::Any
      if kind = item["type"]?.try(&.as_s?)
        return {"type" => JSON::Any.new(kind)} if kind == "custom" || kind == "thinking"
      end
      %w[reasoning_content reasoning reasoning_text].each do |key|
        return {key => JSON::Any.new("")} if item[key]?.try(&.as_s?)
      end
      {} of String => JSON::Any
    end

    # The same model lookup as the pinned Chat wire, including a compatible
    # OpenAI configuration pointing at DeepSeek's host.
    def reasoning_field(model : String) : String?
      return "reasoning_content" if @wire.base_url.downcase.includes?("deepseek.com")
      catalog = Crig::Catalog::Catalog
      catalog.lookup(provider, model).try(&.compat.reasoning_field) ||
        catalog.lookup("moonshot", model.split('/').last).try(&.compat.reasoning_field) ||
        catalog.lookup("openrouter", model).try(&.compat.reasoning_field)
    end

    def call_id_slot : String?
      "/id"
    end

    def result_parts?(model : String) : Bool
      @wire.tool_result_array_content?
    end

    def sends_alone?(block : C::AssistantContent) : Bool
      ids = Crig::Providers::Internal::WireIds.for_target(([] of C::Message), self, model)
      replay = block.replay(self, ids)
      item = replay.item.try(&.as_h?)
      case block.kind
      in .tool_call? then true
      in .text?      then (block.text.try { |text| !text.text.empty? } || false) || (replay.kind.item? && !item.try(&.["audio"]?).nil?)
      in .reasoning?
        replay.kind.item? ? !item.try(&.["type"]?).nil? : replay.identity["type"]?.try(&.as_s?) == "thinking"
      in .opaque? then block.opaque.try(&.item.as_h?).try(&.has_key?("type")) || false
      in .image?  then false
      end
    end
  end
end
