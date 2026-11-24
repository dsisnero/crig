module Crig
  module Completion
    module Options
      # How long an answer should be (upstream `Verbosity`, v0.44 #2750).
      enum Verbosity
        # Terse.
        Low
        # Balanced.
        Medium
        # Detailed.
        High

        # The level's lower-case wire word: `"low"`, `"medium"` or `"high"`.
        def to_wire : String
          case self
          in .low?    then "low"
          in .medium? then "medium"
          in .high?   then "high"
          end
        end

        def self.from_wire(value : String) : self
          case value
          when "low"    then Low
          when "medium" then Medium
          when "high"   then High
          else               raise JSON::ParseException.new("Unknown verbosity: #{value.inspect}", 0, 0)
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
