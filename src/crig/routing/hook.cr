require "../agent/hook"
require "./route_decision"
require "./router"

module Crig
  module Routing
    # The agent hook that makes the chooser the model selection (this port's
    # seam for Chronicle's routed execution): every turn asks the router, the
    # runner selects what it names, and the receipt is recorded before the
    # provider is called.
    #
    # An agent without this hook keeps the normal selection, so a host picks
    # the mode per agent: simple agents select normally, and complex ones
    # route deterministically. A prompt that matches no route selects the
    # model the run would have used anyway, so installing the hook never
    # surprises a single-model agent.
    class Hook
      include AgentHook

      getter router : Router

      def initialize(@router : Router, @record : Bool = true)
        @decisions = [] of RouteDecision
      end

      # Every decision this hook made, in turn order: the run's routing log.
      getter decisions : Array(RouteDecision)

      # Routing decides only the model: the run's events continue as they
      # would without the hook.
      def on_event(ctx : HookContext, event : StepEvent) : Flow
        Flow.cont
      end

      def on_model_select(ctx : HookContext, event : ModelSelection) : ModelSelectionAction
        decision = @router.decide(event.prompt, event.default_model)
        @decisions << decision if @record
        ModelSelectionAction.select(decision.selected)
      end
    end
  end
end
