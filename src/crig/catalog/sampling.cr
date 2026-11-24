module Crig
  module Catalog
    # When a model takes sampling parameters (`temperature`, `top_p`,
    # `top_logprobs`, `logprobs`) — upstream `catalog::Sampling`, whose serde
    # spelling is snake_case.
    enum Sampling
      # Always.
      Any
      # Only while its reasoning is off.
      ReasoningOff
      # Never.
      Never

      # The spelling this value serializes as.
      def to_wire : String
        case self
        in Sampling::Any          then "any"
        in Sampling::ReasoningOff then "reasoning_off"
        in Sampling::Never        then "never"
        end
      end

      def self.from_wire(value : String) : self
        case value
        when "any"           then Any
        when "reasoning_off" then ReasoningOff
        when "never"         then Never
        else                      raise CatalogError.malformed("`#{value}` is not a sampling rule")
        end
      end

      def to_json(json : JSON::Builder) : Nil
        json.string(to_wire)
      end

      def self.new(pull : JSON::PullParser) : self
        from_wire(pull.read_string)
      end

      def self.from_json(string : String) : self
        from_wire(JSON.parse(string).as_s)
      end
    end
  end
end
