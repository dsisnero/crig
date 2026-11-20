require "../effect/effect_family"
require "../effect/effect_kind"
require "../error_kind"
require "../error_report"

module Crig
  module Serve
    # The refusal every adapter gives for an effect of another family (upstream
    # `serve::adapters::wrong_family`): a `handler_unavailable` report naming the
    # handler's family and the effect it was asked to serve. It is a failure the
    # consumer reads as an answer, not a raise, because the dispatch reached a
    # handler that declined it.
    def self.wrong_family(
      handler : Crig::Effect::EffectFamily,
      kind : Crig::Effect::EffectKind,
    ) : Crig::ErrorReport
      Crig::ErrorReport.new(
        Crig::ErrorKind::HandlerUnavailable,
        "a #{handler.name} handler cannot serve a `#{kind.name}` effect",
      )
    end
  end
end

require "./completion_model_adapter"
require "./embedding_model_adapter"
require "./rerank_model_adapter"
