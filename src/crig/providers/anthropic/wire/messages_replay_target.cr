require "./messages_content"

module Crig::Providers::Anthropic::Wire
  # Messages' native history contract, including context-bound thinking.
  class MessagesReplayTarget
    include Crig::Completion::History::ReplayTarget
    alias C = Crig::Completion
    alias H = C::History

    def initialize(@wire : Messages)
    end

    def api : C::Api
      C::Api.new("anthropic.messages")
    end

    def provider : String
      @wire.provider.dialect.name
    end

    def model : String
      @wire.model
    end

    def map_options(request : C::Request::CompletionRequest, fields : C::Options::OptionFields) : C::Options::OptionMap
      @wire.map_options(request, fields)
    end

    def accepts(model : String) : H::Accepts
      images = case provider
               when "anthropic"  then true
               when "zai"        then Crig::Catalog::Catalog.reads_images_or(provider, model) { |name| Crig::Providers::ZAI.reads_images?(name) }
               when "moonshot"   then Crig::Catalog::Catalog.reads_images_or(provider, model) { |name| Crig::Providers::Moonshot.reads_images?(name) }
               when "minimax"    then Crig::Catalog::Catalog.reads_images_or(provider, model) { |name| Crig::Providers::MiniMax.reads_images?(name) }
               when "xiaomimimo" then Crig::Catalog::Catalog.reads_images_or(provider, model) { |name| Crig::Providers::XiaomiMimo.reads_images?(name) }
               else                   true
               end
      H::Accepts.new(images, false, images, true)
    end

    def encodes(_model : String, media : H::Media) : Bool
      case value = media.value
      in C::Image           then media.place != H::Place::Assistant && !MessagesContent.image_source(value).nil?
      in C::Document        then !MessagesContent.document_source(value).nil?
      in C::Audio, C::Video then false
      end
    end

    def normalize_tool_call_id(id : String, _model : String, _source : C::Origin?) : String
      Crig::Providers::Internal::WireIds.legal_call_id(id, 64)
    end

    def identity(item : JSON::Any) : Hash(String, JSON::Any)
      fields = item.as_h? || return {} of String => JSON::Any
      caller = fields["caller"]?
      caller && fields["type"]?.try(&.as_s?) == "tool_use" ? {"caller" => caller} : {} of String => JSON::Any
    end

    def later_system(model : String) : H::LaterSystem
      Crig::Catalog::Catalog.lookup_snapshot("anthropic", model).try(&.compat.mid_conversation_system?) ? H::LaterSystem::InPlace : H::LaterSystem::Leading
    end

    def binds_context?(model : String) : Bool
      return false unless provider == "anthropic"
      Anthropic.claude_spec(model).try(&.compat.binds_context?) || false
    end

    def drops_unbound_items?(request : C::Request::CompletionRequest) : Bool
      thinking = C::Options::Merge.param(self, request, "thinking")
      drops_unbound?(request.model || model, thinking)
    end

    def drops_unbound?(model : String, thinking : JSON::Any?) : Bool
      binds_context?(model) && (thinking.nil? || thinking.as_h?.try(&.["type"]?).try(&.as_s?) == "adaptive")
    end

    def sends_alone?(block : C::AssistantContent) : Bool
      ids = Crig::Providers::Internal::WireIds.for_target(([] of C::Message), self, model)
      !MessagesContent.assistant(block, self, ids).nil?
    end

    def call_id_slot : String?
      "/id"
    end

    def hosted_pair(item : JSON::Any) : {H::Pairing, String}?
      kind = item.as_h?.try(&.["type"]?).try(&.as_s?) || return
      side, key = if kind.ends_with?("_tool_use")
                    {H::Pairing::Use, "id"}
                  elsif kind.ends_with?("_tool_result")
                    {H::Pairing::Result, "tool_use_id"}
                  else
                    return
                  end
      id = item[key]?.try(&.as_s?) || return
      {side, id}
    end
  end
end
