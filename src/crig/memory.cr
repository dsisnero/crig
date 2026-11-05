require "sync-map"
require "./error_report"

module Crig
  module Memory
    # Errors produced by a ConversationMemory backend.
    class MemoryError < Exception
      enum Kind
        Backend
        Policy
        Internal
      end

      getter kind : Kind
      getter detail : String

      def initialize(@kind : Kind, message : String, @detail : String = "", cause : Exception? = nil)
        super(message, cause)
      end

      # The display each kind states, as upstream's `#[error(...)]` attributes
      # do: the kind names itself before the reason.
      def self.backend(message : String, detail : String = "", cause : Exception? = nil) : self
        new(Kind::Backend, "Memory backend error: #{message}", detail, cause)
      end

      # A backend failure wrapping the error that caused it (upstream's
      # `Backend(Box<dyn Error>)`): the message names the reason and the cause
      # is kept, so the report's source chain reaches the error below it.
      def self.backend(error : Exception) : self
        backend(error.message || error.class.name, cause: error)
      end

      def self.policy(message : String, detail : String = "") : self
        new(Kind::Policy, "Memory policy error: #{message}", detail)
      end

      def self.internal(message : String, detail : String = "") : self
        new(Kind::Internal, "Memory internal error: #{message}", detail)
      end

      # The wire form of this failure (upstream `ErrorReport::from`): a backend
      # failure is `MemoryBackend`, a rejected history is `MemoryPolicy`, and a
      # violated invariant is `Internal`. None of them is retryable on the wire,
      # and none carries a provider reply.
      def report : Crig::ErrorReport
        Crig::ErrorReport.new(
          case @kind
          in .backend?  then Crig::ErrorKind::MemoryBackend
          in .policy?   then Crig::ErrorKind::MemoryPolicy
          in .internal? then Crig::ErrorKind::Internal
          end,
          message || @kind.to_s,
          source_chain: Crig::ErrorReport.source_chain(cause),
        )
      end
    end

    # A persistent conversation history backend.
    #
    # Implementors store an ordered list of Messages per conversation_id.
    # Rig invokes `load` before sending a prompt and `append` after a
    # successful turn.
    module ConversationMemory
      abstract def load(conversation_id : String) : Array(Crig::Completion::Message)
      abstract def append(conversation_id : String, messages : Array(Crig::Completion::Message)) : Nil
      abstract def clear(conversation_id : String) : Nil
    end

    # Type alias for a history-shaping closure applied during load.
    # Takes the full message list and returns a transformed list.
    alias MessageFilter = Proc(Array(Crig::Completion::Message), Array(Crig::Completion::Message))

    # A side-channel for messages that a memory policy or adapter removes
    # from active history during ConversationMemory#load.
    #
    # Hooks should be inexpensive: they run inline on every load that produces
    # demoted messages.
    module DemotionHook
      abstract def on_demote(conversation_id : String, messages : Array(Crig::Completion::Message)) : Nil
    end

    # A DemotionHook that does nothing. Useful as a default when an adapter
    # requires a hook value but the caller has no long-tail store wired up yet.
    struct NoopDemotionHook
      include DemotionHook

      def on_demote(conversation_id : String, messages : Array(Crig::Completion::Message)) : Nil
      end
    end

    # Derives a single Message-shaped artifact from a slice of messages that
    # a memory policy has evicted from the active window.
    #
    # Implementations typically wrap an LLM call or a pure template rollup.
    #
    # `carry_over` is the artifact produced by the previous compaction for
    # this conversation, if any. Implementations that want a recursive summary
    # should summarize `evicted` together with `carry_over`.
    module Compactor
      abstract def compact(
        conversation_id : String,
        evicted : Array(Crig::Completion::Message),
        carry_over : Crig::Completion::Message?,
      ) : Crig::Completion::Message
    end

    # A simple thread-safe in-memory ConversationMemory backed by a Hash.
    #
    # Messages are stored in process memory only and lost on restart.
    class InMemoryConversationMemory
      include ConversationMemory

      @store : Sync::Map(String, Array(Crig::Completion::Message))
      @filter : MessageFilter?

      def initialize
        @store = Sync::Map(String, Array(Crig::Completion::Message)).new
        @filter = nil
      end

      # Apply a filter to the loaded message list on every load.
      def with_filter(filter : MessageFilter) : self
        @filter = filter
        self
      end

      # Load the full conversation history for conversation_id.
      # Returns an empty Array if the conversation has no stored messages.
      def load(conversation_id : String) : Array(Crig::Completion::Message)
        messages = @store[conversation_id]?.try(&.dup) || [] of Crig::Completion::Message
        if f = @filter
          f.call(messages)
        else
          messages
        end
      end

      # Append messages to the conversation identified by conversation_id.
      def append(conversation_id : String, messages : Array(Crig::Completion::Message)) : Nil
        @store.compute(conversation_id) do |existing, present|
          if present
            existing.concat(messages)
            {existing, Sync::Map::ComputeOp::Update}
          else
            {messages, Sync::Map::ComputeOp::Update}
          end
        end
      end

      # Remove all stored messages for conversation_id.
      def clear(conversation_id : String) : Nil
        @store.delete(conversation_id)
      end
    end
  end
end
