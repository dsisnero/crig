module Crig::Providers::Ollama::Wire
  # The native daemon's history policy; preparation replaces unsupported media.
  class ChatTarget
    include Crig::Completion::History::ReplayTarget
    alias C = Crig::Completion
    alias H = C::History

    def initialize(@wire : Chat)
    end

    def api : C::Api
      C::Api.new("ollama.chat")
    end

    def provider : String
      "ollama"
    end

    def model : String
      @wire.model
    end

    def map_options(request : C::Request::CompletionRequest, fields : C::Options::OptionFields) : C::Options::OptionMap
      @wire.map_options(request, fields)
    end

    def accepts(model : String) : H::Accepts
      H::Accepts.new(true, false, false, true)
    end

    def encodes(model : String, media : H::Media) : Bool
      value = media.value
      value.is_a?(C::Image) && media.place == H::Place::User && value.data.kind.base64?
    end

    def call_id_slot : String?
      "/id"
    end

    def sends_alone?(block : C::AssistantContent) : Bool
      case block.kind
      in .tool_call?       then true
      in .text?            then block.text.try { |value| !value.text.empty? } || false
      in .reasoning?       then block.reasoning.try { |value| !value.text.empty? } || false
      in .image?, .opaque? then false
      end
    end
  end
end
