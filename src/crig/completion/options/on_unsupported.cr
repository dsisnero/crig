module Crig
  module Completion
    module Options
      # What happens to an option the wire or model cannot honour (upstream
      # `OnUnsupported`, v0.44 #2750). An unset policy acts as `Error`, so an
      # option that would be dropped fails the request unless the caller asked
      # otherwise.
      enum OnUnsupported
        # The request fails with an `UnsupportedOption`.
        Error
        # The option is skipped with a warning.
        Ignore

        # The policy's lower-case wire word: `"error"` or `"ignore"`.
        def to_wire : String
          case self
          in .error?  then "error"
          in .ignore? then "ignore"
          end
        end

        def self.from_wire(value : String) : self
          case value
          when "error"  then Error
          when "ignore" then Ignore
          else               raise JSON::ParseException.new("Unknown unsupported-option policy: #{value.inspect}", 0, 0)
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
