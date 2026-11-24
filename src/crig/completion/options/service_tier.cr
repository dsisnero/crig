module Crig
  module Completion
    module Options
      # The processing tier a request asks for (upstream `ServiceTier`, v0.44
      # #2750).
      enum ServiceTier
        # The provider chooses.
        Auto
        # The standard tier.
        Default
        # Cheaper, slower processing.
        Flex
        # Faster, dearer processing.
        Priority

        # The tier's lower-case wire word: `"auto"`, `"default"`, `"flex"` or
        # `"priority"`.
        def to_wire : String
          case self
          in .auto?     then "auto"
          in .default?  then "default"
          in .flex?     then "flex"
          in .priority? then "priority"
          end
        end

        def self.from_wire(value : String) : self
          case value
          when "auto"     then Auto
          when "default"  then Default
          when "flex"     then Flex
          when "priority" then Priority
          else                 raise JSON::ParseException.new("Unknown service tier: #{value.inspect}", 0, 0)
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
end
