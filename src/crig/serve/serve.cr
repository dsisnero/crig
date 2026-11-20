require "../effect/effect_kind"
require "../effect/handler_descriptor"
require "./dispatch"
require "./reply"

module Crig
  module Serve
    # The report of a dispatch a consumer stopped waiting for (upstream
    # `serve::cancelled`): never retryable, because the consumer ended it, not
    # the provider.
    def self.cancelled : Crig::ErrorReport
      Crig::ErrorReport.new(
        Crig::ErrorKind::Cancelled,
        "the consumer cancelled the dispatch before it was answered",
        retryable: false,
      )
    end

    # A registered effect handler that answers with an outcome or an owned stream
    # (upstream `serve::Serve`, #2538).
    #
    # Provider and tool authors do not implement this directly: the adapters in
    # `serve/` wrap models, tools, memories and indexes. A host implements it for
    # out-of-tree kinds, or for a replayer.
    #
    # Upstream's `Family` associated type is not here: Crystal has no associated
    # types, and the family a typed registration checks is the one the descriptor
    # advertises (`HandlerDescriptor#family`).
    abstract class Serve
      # What this handler is: the family-keyed description a typed view checks at
      # bind time and a scene serializes.
      abstract def descriptor : Crig::Effect::HandlerDescriptor

      # Prepare an answer or an owned stream for the driver to consume. There are
      # no futures here, so the answer is returned rather than awaited; a stream's
      # execution continues as its consumer pulls it.
      abstract def serve(kind : Crig::Effect::EffectKind, dispatch : Dispatch) : Reply
    end
  end
end
