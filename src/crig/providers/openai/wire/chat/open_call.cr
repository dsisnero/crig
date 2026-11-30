module Crig::Providers::OpenAI::Wire::Chat
  # A Chat call held until its message ends (chat.rs::OpenCall).
  class OpenCall
    getter at : UInt64
    property id : String?
    getter? opaque : Bool
    property arguments : String

    def initialize(@at : UInt64, @id : String?, @opaque : Bool, @arguments : String)
    end

    def complete? : Bool
      !Crig::JSONUtils.parse_tool_arguments(@arguments).as_h?.nil?
    rescue JSON::ParseException
      false
    end
  end
end
