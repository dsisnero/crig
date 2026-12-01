module Crig::Providers::Anthropic::Wire
  # How the pinned Messages wire requests incremental tool arguments.
  enum ToolInputStreaming
    Eager
    BetaHeader
    Off

    def to_json(json : JSON::Builder) : Nil
      json.string(to_s.underscore)
    end

    def self.new(pull : JSON::PullParser) : self
      from_wire(pull.read_string)
    end

    def self.from_wire(value : String) : self
      case value
      when "eager"       then Eager
      when "beta_header" then BetaHeader
      when "off"         then Off
      else                    raise ArgumentError.new("unknown tool input streaming `#{value}`")
      end
    end
  end
end
