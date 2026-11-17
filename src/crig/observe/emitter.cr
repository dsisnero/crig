require "json"

module Crig
  module Observe
    # A stable emitter name and optional version (upstream `observe::Emitter`,
    # #2502): who owns the decision or the observation. `unknown` explicitly
    # represents unavailable attribution; it is never inferred from an outcome.
    struct Emitter
      # The name `unknown` is reserved for the explicit unknown emitter.
      UNKNOWN_NAME = "unknown"

      # The emitter's stable name (`rig-ecs/bus`, a layer's name, a host
      # system's name).
      getter name : String
      # Its declared version, when it has one.
      getter version : String?

      def initialize(@name : String, @version : String? = nil)
      end

      # A named, unversioned emitter.
      def self.named(name : String) : self
        new(name)
      end

      # A named, versioned emitter.
      def self.versioned(name : String, version : String) : self
        new(name, version)
      end

      # The fact landed; the runtime does not know which policy made it. A host
      # emitter must name itself otherwise.
      def self.unknown : self
        named(UNKNOWN_NAME)
      end

      # Whether this is the explicit unknown emitter, by its reserved name.
      def unknown? : Bool
        @name == UNKNOWN_NAME
      end

      def ==(other : self) : Bool
        @name == other.name && @version == other.version
      end

      def hash(hasher)
        @name.hash(hasher)
        @version.hash(hasher)
      end

      def to_s(io : IO) : Nil
        io << @name
        if value = @version
          io << '@' << value
        end
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "name", @name
          if value = @version
            json.field "version", value
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        name = nil
        version = nil
        pull.read_object do |key|
          case key
          when "name"    then name = pull.read_string
          when "version" then version = pull.read_string
          else                pull.skip
          end
        end
        new(
          name || raise JSON::ParseException.new("an emitter needs a name", pull.location[0], pull.location[1]),
            version,
        )
      end
    end
  end
end
