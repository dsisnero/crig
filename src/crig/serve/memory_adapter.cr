require "../effect/effect_family"
require "../effect/effect_kind"
require "../effect/handler_descriptor"
require "../effect/memory_op"
require "../effect/memory_outcome"
require "../effect/outcome"
require "../error_report"
require "../memory"
require "./dispatch"
require "./reply"
require "./serve"

module Crig
  module Serve
    # A conversation memory as a handler (upstream `serve::adapters::
    # MemoryAdapter`, #2538).
    #
    # The bare `memory` key is an agent's own memory; `labelled` serves a backend
    # under `memory:<label>`, so a host can run several (per tenant, per store) on
    # one bus and dispatch to each by key. Upstream is generic over the memory
    # trait for the same reason the tool adapter is generic over its tool: the
    # backend's type is the caller's, and the bus only needs the three calls.
    class MemoryAdapter(M) < Serve
      # The wrapped backend.
      getter memory : M
      # The label it is served under, or nil for an agent's own memory.
      getter label : String?

      def initialize(@memory : M, @label : String? = nil)
      end

      # Wrap `memory` under `memory:<label>`.
      def self.labelled(label : String, memory : M) : MemoryAdapter(M) forall M
        new(memory, label)
      end

      def descriptor : Crig::Effect::HandlerDescriptor
        named = @label
        Crig::Effect::HandlerDescriptor.new(
          named ? Crig::Effect.memory_key(named) : Crig::Effect::HandlerKey.from("memory"),
          Crig::Effect::FamilyDescriptor.memory,
        )
      end

      def serve(kind : Crig::Effect::EffectKind, dispatch : Dispatch) : Reply
        unless kind.kind.memory?
          return Reply.failure(Crig::Serve.wrong_family(Crig::Effect::EffectFamily::Memory, kind))
        end

        operation = kind.op
        return Reply.failure(unserved) unless operation

        Reply.outcome(Crig::Effect::Outcome.memory(answer(operation)))
      rescue error : Crig::ProviderError
        Reply.failure(error.report)
      end

      # One operation against the backend, read back as the bus's answer.
      private def answer(operation : Crig::Effect::MemoryOp) : Crig::Effect::MemoryOutcome
        conversation = operation.conversation
        case operation.kind
        in .load?
          Crig::Effect::MemoryOutcome.loaded(@memory.load(conversation.to_s))
        in .append?
          @memory.append(conversation.to_s, operation.messages || [] of Crig::Completion::Message)
          Crig::Effect::MemoryOutcome.appended
        in .clear?
          @memory.clear(conversation.to_s)
          Crig::Effect::MemoryOutcome.cleared
        end
      end

      private def unserved : Crig::ErrorReport
        Crig::ErrorReport.new(
          Crig::ErrorKind::HandlerUnavailable,
          "a memory effect needs its operation",
        )
      end
    end
  end
end
