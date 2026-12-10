require "../../error_report"

module Crig
  module Cassette
    module EffectLog
      # A shared signal for refusals a replayer generated, separate from error
      # outcomes stored in the log (upstream `ReplayRefusals`). A delivery
      # scheduler can stop waiting for an impossible trace without mistaking a
      # recorded divergence for a new refusal.
      class ReplayRefusals
        @pending : Crig::ErrorReport?

        def initialize
          @pending = nil
        end

        # The first pending refusal, leaving nothing behind.
        def take : Crig::ErrorReport?
          report = @pending
          @pending = nil
          report
        end

        # A replayer's write: the first refusal wins, and recorded error outcomes
        # never signal here.
        def report(report : Crig::ErrorReport) : Nil
          @pending = report if @pending.nil?
        end
      end
    end
  end
end
