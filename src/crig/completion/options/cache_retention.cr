module Crig
  module Completion
    module Options
      # How long the provider keeps the prompt prefix cached (upstream
      # `CacheRetention`, v0.44 #2750).
      enum CacheRetention
        # Do not cache.
        None
        # The provider's short retention, typically minutes.
        Short
        # The provider's long retention, typically an hour or more.
        Long

        # The retention's lower-case wire word: `"none"`, `"short"` or `"long"`.
        def to_wire : String
          case self
          in .none?  then "none"
          in .short? then "short"
          in .long?  then "long"
          end
        end

        def self.from_wire(value : String) : self
          case value
          when "none"  then None
          when "short" then Short
          when "long"  then Long
          else              raise JSON::ParseException.new("Unknown cache retention: #{value.inspect}", 0, 0)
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
