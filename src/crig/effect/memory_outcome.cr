require "../completion/message"
require "../completion/stored_object"

module Crig
  module Effect
    # The answer to a memory operation (upstream `effect::MemoryOutcome`, #2538),
    # tagged `memory`: a load carries the history it read, an append or a clear
    # carries nothing.
    struct MemoryOutcome
      enum Kind
        Loaded
        Appended
        Cleared
      end

      getter kind : Kind
      # `Loaded`: the messages the memory held.
      getter messages : Array(Crig::Completion::Message)?

      def initialize(@kind : Kind, @messages : Array(Crig::Completion::Message)? = nil)
      end

      # The loaded history.
      def self.loaded(messages : Array(Crig::Completion::Message)) : self
        new(Kind::Loaded, messages)
      end

      # The append succeeded.
      def self.appended : self
        new(Kind::Appended)
      end

      # The clear succeeded.
      def self.cleared : self
        new(Kind::Cleared)
      end

      def to_wire : String
        case @kind
        in .loaded?   then "loaded"
        in .appended? then "appended"
        in .cleared?  then "cleared"
        end
      end

      # The fields this answer contributes to `Outcome`'s envelope: the
      # `memory` tag and, for a load, its history (upstream's serde is flattened
      # there, so the two writers agree).
      def write_fields(json : JSON::Builder) : Nil
        json.field "memory", to_wire
        if messages = @messages
          json.field "messages" do
            json.array { messages.each(&.to_json(json)) }
          end
        end
      end

      def to_json(json : JSON::Builder) : Nil
        json.object { write_fields(json) }
      end

      # A loaded history is read from its own tokens (`StoredObject`), so a
      # message keeps the exact offsets it stored.
      def self.new(pull : JSON::PullParser) : self
        object = Crig::Completion::StoredObject.new(pull)
        tag = object.string?("memory")
        raise JSON::ParseException.new("MemoryOutcome requires a memory tag", 0, 0) if tag.nil?

        case tag
        when "loaded"
          messages = object.optional("messages", Array(Crig::Completion::Message))
          if messages.nil?
            raise JSON::ParseException.new("A loaded memory outcome requires its messages", 0, 0)
          end

          loaded(messages)
        when "appended" then appended
        when "cleared"  then cleared
        else
          raise Crig::ProviderError.response("Unknown memory outcome: #{tag}")
        end
      end
    end
  end
end
