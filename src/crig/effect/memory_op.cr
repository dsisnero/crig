require "../id"
require "../completion/message"

module Crig
  module Effect
    # A conversation-memory operation (upstream `effect::MemoryOp`, #2538): the
    # transcription of `ConversationMemory`, tagged `op` with the conversation
    # every variant names and the messages only an append carries.
    struct MemoryOp
      enum Kind
        Load
        Append
        Clear
      end

      getter kind : Kind
      # The conversation every operation names.
      getter conversation : Crig::ConversationId
      # `Append`: the messages, in order.
      getter messages : Array(Crig::Completion::Message)?

      def initialize(
        @kind : Kind,
        @conversation : Crig::ConversationId,
        @messages : Array(Crig::Completion::Message)? = nil,
      )
      end

      # Load a conversation's history.
      def self.load(conversation : Crig::ConversationId) : self
        new(Kind::Load, conversation)
      end

      # Append messages to a conversation.
      def self.append(conversation : Crig::ConversationId, messages : Array(Crig::Completion::Message)) : self
        new(Kind::Append, conversation, messages)
      end

      # Clear a conversation.
      def self.clear(conversation : Crig::ConversationId) : self
        new(Kind::Clear, conversation)
      end

      def load? : Bool
        @kind.load?
      end

      def append? : Bool
        @kind.append?
      end

      def clear? : Bool
        @kind.clear?
      end

      # The operation's wire spelling (upstream's
      # `#[serde(tag = "op", rename_all = "snake_case")]`).
      def to_wire : String
        case @kind
        in .load?   then "load"
        in .append? then "append"
        in .clear?  then "clear"
        end
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "op", to_wire
          json.field "conversation", @conversation.as_str
          if appended = @messages
            json.field "messages" { json.array { appended.each(&.to_json(json)) } }
          end
        end
      end

      # A read-back restores the operation the tag names; an unknown one, and an
      # append without its messages, are parse failures rather than a load or an
      # empty append.
      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        tag = value["op"]?.try(&.as_s?)
        raise "A memory operation requires its op tag" if tag.nil?

        conversation_id = value["conversation"]?.try(&.as_s?)
        raise "A memory operation requires its conversation" if conversation_id.nil?

        conversation = Crig::ConversationId.from(conversation_id)
        case tag
        when "load"  then load(conversation)
        when "clear" then clear(conversation)
        when "append"
          messages = value["messages"]?.try(&.as_a?)
          raise "An append operation requires its messages" if messages.nil?

          append(conversation, messages.map { |message| Crig::Completion::Message.from_json(message.to_json) })
        else
          raise JSON::ParseException.new("Unknown memory operation: #{tag.inspect}", 0, 0)
        end
      end
    end
  end
end
