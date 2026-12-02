module Crig::Providers::Cohere
  # Which API handles a request; the native endpoint is opt-in.
  enum ChatRoute
    Auto
    Native
    Compatibility

    def self.from_wire(value : String) : self
      case value
      when "auto"          then Auto
      when "native"        then Native
      when "compatibility" then Compatibility
      else                      raise JSON::ParseException.new("Unknown Cohere chat route: #{value}", 0, 0)
      end
    end
  end
end
