module Crig::Providers::Cohere::Wire
  # The native event or whole reply exactly as sent.
  struct ChatEvent
    getter document : JSON::Any

    def initialize(@document : JSON::Any)
    end

    def kind : String
      @document.as_h?.try(&.["type"]?).try(&.as_s?) || ""
    end

    def index : UInt64
      index = Crig::JSONUtils::Lenient.u64(@document, "index") || raise Crig::ProviderError.response("Cohere `#{kind}` names no index")
      ChatDecoder.checked(index)
    end

    def message(key : String) : JSON::Any
      fields = @document.dig?("delta", "message", key).try(&.as_h?) || {} of String => JSON::Any
      JSON::Any.new(fields)
    end
  end
end
