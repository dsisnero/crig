require "../effect/effect_id"
require "../effect/effect_kind"
require "./decision"
require "./verdict"

module Crig
  module Serve
    # Host policy before a handler and after its first answer (upstream
    # `serve::Intercept`, #2538).
    #
    # There are no futures here: `before` and `after` answer directly, so a
    # policy that would wait on something does its waiting before it is called.
    # The layer's name identifies the policy when recording and validating a
    # replay.
    abstract class Intercept
      # The layer's name, as the log records it.
      abstract def name : String

      # Before the handler: the dispatch as it will be served, or not.
      abstract def before(id : Crig::Effect::EffectId, kind : Crig::Effect::EffectKind) : Decision

      # After the handler: the answer as the consumer will receive it. For a
      # streaming dispatch, `answer` is the fold of the events (the completion the
      # record stores).
      abstract def after(
        id : Crig::Effect::EffectId,
        kind : Crig::Effect::EffectKind,
        answer : Crig::Effect::Outcome | Crig::ErrorReport,
      ) : Verdict
    end
  end
end
