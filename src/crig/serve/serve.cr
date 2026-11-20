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

    # Serve one effect with no driver at all (upstream `serve::serve_inline`): the
    # caller asks the erased handler directly and folds the reply to its answer.
    #
    # This is this port's dispatch model stated as a helper — a dispatch is a
    # direct call, so an inline one builds its own context (`EffectId` zero, no
    # streaming verdict) and attaches nothing.
    def self.serve_inline(
      handler : ErasedHandler,
      kind : Crig::Effect::EffectKind,
    ) : Crig::Effect::Outcome | Crig::ErrorReport
      serve_inline_with(handler, kind, [] of Crig::Tool::ScopeBox)
    end

    # Serve one effect inline with the runtime handles the call runs under
    # (upstream `serve::serve_inline_with`): what a tool call is lent for its
    # length, so a nested call reads them back by type.
    def self.serve_inline_with(
      handler : ErasedHandler,
      kind : Crig::Effect::EffectKind,
      scopes : Array(Crig::Tool::ScopeBox),
    ) : Crig::Effect::Outcome | Crig::ErrorReport
      dispatch = Dispatch.new(Crig::Effect::EffectId.new(0), false)
      dispatch = dispatch.with_scopes(Crig::Tool::Scopes.new(scopes))
      handler.handle(kind, dispatch).into_outcome
    end

    # Answer a deferred dispatch inside a scope (upstream's `Drop` on a
    # `Resolver`, stated with `ensure`): the responder is abandoned when the block
    # leaves without answering, so a responder that raises or returns early leaves
    # the reader the established failure instead of an unanswered dispatch. Crystal
    # has no destructors, so this is where the drop is deterministic; `#abandon`
    # stays the direct path and the GC finalizer the last resort.
    def self.answer(resolver : Resolver, & : Resolver ->) : Nil
      begin
        yield resolver
      ensure
        resolver.abandon unless resolver.closed?
      end
    end
  end
end
