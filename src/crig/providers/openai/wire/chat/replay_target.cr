require "./body_rewrite"
require "./image_policy"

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

    # Whether the requested `model` reads user images, through the pinned
    # `image_rule`: OpenAI's documented model rule on OpenAI and Azure alike, each
    # other vendor's own rule, and text content only on DeepSeek and Mira.
    # Assistant images are never read on this wire, images in tool results only on
    # a dialect that says so, and tools where the dialect takes them.
    def accepts(model : String) : H::Accepts
      images = ImagePolicy.reads?(provider, @wire.quirks.rewrite, model)
      H::Accepts.new(images, false, images && @wire.quirks.supports_image_tool_results?, @wire.quirks.supports_tools?)
    end

    # What the Chat encoder carries, by dialect (upstream
    # `ReplayTarget::encodes`): an image as a URL or typed data; audio as data;
    # video as a URL or typed data, except to OpenAI, Azure and Mistral; a PDF as
    # data, or as a URL OpenRouter or Mistral fetches; a file id where the dialect
    # takes one; and a string document as text. DeepSeek and Mira take text only;
    # Cohere and Ollama take no media but images, and Ollama only images as data.
    def encodes(_model : String, media : H::Media) : Bool
      case value = media.value
      in C::Image    then encodes_image?(media, value)
      in C::Audio    then files? && value.data.kind.base64?
      in C::Video    then encodes_video?(value)
      in C::Document then encodes_document?(value)
      end
    end

    # Whether this dialect sends content-part media at all (DeepSeek and Mira
    # take text content only).
    private def parts? : Bool
      rewrite = @wire.quirks.rewrite
      !(rewrite.deep_seek? || rewrite.mira?)
    end

    # Whether this dialect sends media beyond images. Cohere and Ollama read
    # images and text, and no other media; Perplexity reads no files. This build
    # serves Cohere and Ollama through their own wires, and Ollama's `/v1` route
    # is registered in Phase 10, so those two names are stated here for parity
    # with the pin, which registers both on this wire.
    private def files? : Bool
      parts? && !@wire.quirks.rewrite.perplexity? && !{"cohere", "ollama"}.includes?(provider)
    end

    # An image as a URL or typed data, never in an assistant turn, and never as
    # a URL to Ollama, which reads it as data.
    private def encodes_image?(media : H::Media, image : C::Image) : Bool
      parts? &&
        media.place != H::Place::Assistant &&
        linked?(image.data, !image.media_type.nil?) &&
        !(provider == "ollama" && image.data.kind.url?)
    end

    # Video as a URL or typed data, except to OpenAI, Azure and Mistral.
    private def encodes_video?(video : C::Video) : Bool
      files? &&
        !@wire.quirks.rewrite.mistral? &&
        !{Wire::Dialects::OPENAI.name, Wire::Dialects::AZURE.name}.includes?(provider) &&
        linked?(video.data, !video.media_type.nil?)
    end

    # A document as text, data, a fetchable URL or a file id, by source.
    private def encodes_document?(document : C::Document) : Bool
      pdf = document.media_type == C::DocumentMediaType::PDF
      case document.data.kind
      in .string?         then !pdf
      in .file_id?        then files? && @wire.quirks.accepts_file_ids?
      in .base64?         then files? && pdf
      in .url?            then pdf && fetchable_url?
      in .raw?, .unknown? then false
      end
    end

    # Whether this dialect fetches a linked document itself (OpenRouter and
    # Mistral).
    private def fetchable_url? : Bool
      rewrite = @wire.quirks.rewrite
      rewrite.open_router? || rewrite.mistral?
    end

    # A source the wire carries as it is (a URL), or as typed data.
    private def linked?(source : C::DocumentSourceKind, typed : Bool) : Bool
      case source.kind
      in .url?                                 then true
      in .base64?                              then typed
      in .raw?, .file_id?, .string?, .unknown? then false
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

    # The field every assistant message carries its reasoning under, empty when
    # the turn has none (upstream `Chat::reasoning_field`): the dialect's own,
    # `reasoning_content` for a compatible configuration pointing at DeepSeek's
    # host, and the field a catalog entry names for the model on this dialect, on
    # Moonshot's own API under its last path segment, or on OpenRouter under its
    # full id. Each lookup is asked for the field, not just the entry, so a
    # gateway's own row without one does not hide the vendor's.
    def reasoning_field(model : String) : String?
      catalog = Crig::Catalog::Catalog
      listed = catalog.lookup(provider, model).try(&.compat.reasoning_field) ||
               catalog.lookup("moonshot", model.split('/').last).try(&.compat.reasoning_field) ||
               catalog.lookup("openrouter", model).try(&.compat.reasoning_field)
      @wire.quirks.reasoning_field || (deepseek_host? ? "reasoning_content" : nil) || listed
    end

    # A compatible configuration pointing at DeepSeek's host carries its
    # reasoning the way the dialect does, even though it names no quirk.
    private def deepseek_host? : Bool
      @wire.base_url.downcase.includes?("deepseek.com")
    end

    def call_id_slot : String?
      "/id"
    end

    # The dialect's own later-system policy (pinned `Chat::later_system`).
    def later_system(_model : String) : H::LaterSystem
      @wire.quirks.later_system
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
