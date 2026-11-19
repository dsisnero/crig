require "../completion/message"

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

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        tag = value["memory"]?.try(&.as_s?) || raise "MemoryOutcome requires a memory tag"
        case tag
        when "loaded"
          messages = value["messages"]?.try(&.as_a?) || raise "A loaded memory outcome requires its messages"
          loaded(messages.map { |message| Crig::Completion::Message.from_json(message.to_json) })
        when "appended" then appended
        when "cleared"  then cleared
        else
          raise Crig::ProviderError.response("Unknown memory outcome: #{tag}")
        end
      end
    end
  end
end
