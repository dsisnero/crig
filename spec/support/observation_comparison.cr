require "../../src/crig"

# Comparing deterministic observation traces (upstream
# `test_utils::observations`). These checks are not an execution-equivalence
# contract: they compare the semantic fields and ignore measurements.
module Crig
  module Observe
    module Comparison
      # Every semantic field agrees.
      struct Equal
      end

      # The traces diverge here.
      struct Diverged
        # Where.
        getter divergence : Divergence

        def initialize(@divergence : Divergence)
        end
      end

      # The traces cannot be compared: one is incomplete.
      struct Incomparable
        # Why.
        getter reason : Reason

        def initialize(@reason : Reason)
        end
      end
    end

    # Where two traces first disagree on a semantic field.
    struct Divergence
      # The index of the first observation that differs, or the length of the
      # shorter trace when one is a prefix of the other.
      getter index : Int32
      getter expected : Observation?
      getter actual : Observation?

      def initialize(@index : Int32, @expected : Observation?, @actual : Observation?)
      end
    end

    alias TraceComparison = Comparison::Equal | Comparison::Diverged | Comparison::Incomparable

    # Compare two traces on their semantic fields: subject, stage, emitter,
    # action and sequence. Measurements (`Observation#at`) and the session name
    # are ignored. An incomplete trace (dropped facts) is incomparable, never
    # equal: a missing fact is not evidence of agreement.
    #
    # A provider-boundary fact's `analysis` is volatile diagnostics rather than
    # semantics, so it is stripped before comparing; the correlation (operation,
    # attempt, host attempt) and the event stay.
    def self.compare(expected : ObservationTrace, actual : ObservationTrace) : TraceComparison
      unless expected.complete?
        return Comparison::Incomparable.new(
          Reason.with_detail("incomplete_expected", "the expected trace dropped #{expected.dropped} facts"),
        )
      end
      unless actual.complete?
        return Comparison::Incomparable.new(
          Reason.with_detail("incomplete_actual", "the actual trace dropped #{actual.dropped} facts"),
        )
      end

      longest = Math.max(expected.observations.size, actual.observations.size)
      (0...longest).each do |index|
        left = semantic(expected.observations[index]?)
        right = semantic(actual.observations[index]?)
        unless left == right
          return Comparison::Diverged.new(Divergence.new(index, left, right))
        end
      end

      Comparison::Equal.new
    end

    private def self.semantic(observation : Observation?) : Observation?
      observation.try do |found|
        Observation.new(found.subject, found.stage, found.emitter, without_analysis(found.action), seq: found.seq)
      end
    end

    private def self.without_analysis(action : Action) : Action
      adapter = action.adapter
      return action unless adapter

      Action.adapter(
        AdapterObservation.new(
          adapter.operation,
          adapter.event,
          attempt: adapter.attempt,
          host_attempt: adapter.host_attempt,
        ),
      )
    end
  end
end
