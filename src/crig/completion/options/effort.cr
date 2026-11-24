module Crig
  module Completion
    module Options
      # A portable reasoning effort level, lowest first (upstream `Effort`,
      # v0.44 #2750). The wire word is upstream's serde spelling, which is the
      # only place `XHigh` is spelled without its underscore.
      enum Effort
        Minimal
        Low
        Medium
        High
        XHigh
        Max

        # The level's lower-case wire word: `"minimal"`, `"low"`, `"medium"`,
        # `"high"`, `"xhigh"` or `"max"`.
        def to_wire : String
          case self
          in .minimal? then "minimal"
          in .low?     then "low"
          in .medium?  then "medium"
          in .high?    then "high"
          in .x_high?  then "xhigh"
          in .max?     then "max"
          end
        end

        def self.from_wire(value : String) : self
          case value
          when "minimal" then Minimal
          when "low"     then Low
          when "medium"  then Medium
          when "high"    then High
          when "xhigh"   then XHigh
          when "max"     then Max
          else                raise JSON::ParseException.new("Unknown reasoning effort: #{value.inspect}", 0, 0)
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
