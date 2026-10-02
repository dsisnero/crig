module Crig::Providers::Venice
  enum WebSearchMode
    Off
    On
    Auto

    def to_wire : String
      to_s.downcase
    end

    def self.parse(value : String) : self
      case value
      when "off"  then Off
      when "on"   then On
      when "auto" then Auto
      else
        raise Crig::Completion::CompletionError.new("Unknown Venice web search mode: #{value}")
      end
    end
  end
end
