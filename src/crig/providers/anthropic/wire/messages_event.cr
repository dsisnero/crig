module Crig::Providers::Anthropic::Wire
  # One raw Messages event; nested fields are validated only when consumed.
  struct MessagesEvent
    getter fields : JSON::Any
    getter raw : String?

    def initialize(@fields : JSON::Any, @raw : String? = nil)
    end

    def kind : String
      Crig::JSONUtils::Lenient.str(@fields, "type") || ""
    end

    def index : UInt64
      Crig::JSONUtils::Lenient.u64(@fields, "index") || raise Crig::ProviderError.response("Anthropic `#{kind}` names no block index")
    end

    def item(key : String) : JSON::Any
      item = Crig::JSONUtils::Lenient.get(@fields, key)
      return item if item && Crig::JSONUtils::Lenient.str(item, "type")
      raise Crig::ProviderError.response("Anthropic `#{kind}` carries no `#{key}` with a string `type`")
    end
  end
end
