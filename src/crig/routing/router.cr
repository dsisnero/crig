require "json"
require "../completion"
require "../decision/answer"
require "../decision/choice_answer"
require "../decision/evaluation_result"
require "../decision/source"
require "../agent/model_handle"
require "./policy"
require "./route_decision"

module Crig
  module Routing
    # The chooser: a pure function of the policy and the prompt (Chronicle's
    # `Router#preview`). It sends nothing; the runner selects the model it
    # names, and the receipt can be logged before the call.
    #
    # It is also a `Crig::Decision::Source`, so a caller can ask it the same
    # typed question it asks a hosted service ("which model should answer?"):
    # `evaluate` answers a `Decision::Choice` question whose labels are the
    # candidate handles' labels, and validates the answer the way any other
    # decision is validated.
    class Router
      include Crig::Decision::Source

      # The model a local source reports, so a result says where it came from.
      MODEL = "routing"

      getter policy : Policy

      def initialize(@policy : Policy)
      end

      # The decision for `prompt`. `default_model` overrides the policy's
      # default for this call — the agent passes the model it would have used
      # without routing, so an unmatched prompt keeps the normal selection.
      def decide(
        prompt : Crig::Completion::Message | String,
        default_model : ModelHandle? = nil,
      ) : RouteDecision
        text = prompt_text(prompt)
        route, confidence = @policy.route_for(text)
        return default_decision(default_model || @policy.default_model) unless route

        targets = matched_targets(route)
        selected = route.target
        probabilities = labels(targets).to_h { |label| {label, 0.0} }
        probabilities[label_of(selected, targets)] = 1.0
        choice = Crig::Decision::ChoiceAnswer(String).new(
          label_of(selected, targets),
          probabilities,
          confidence,
        )
        RouteDecision.new(
          route.name,
          selected,
          targets,
          choice,
          "route \"#{route.name}\" matched #{route.match_count(text, @policy.match_distance)} of " \
          "#{route.keywords.size} keywords at priority #{route.priority}",
          true,
          route.intent,
        )
      end

      # Answer a typed question about `state`: a `Decision::Choice` whose
      # labels are this policy's candidate handles. A question that asks about
      # other labels, or is not a choice question, is refused by the same
      # validation every decision goes through.
      def evaluate(state, query : Q) forall Q
        decision = decide(state)
        answer = Crig::Decision::Answer.new(
          Crig::Decision::Answer::Kind::Choice,
          probabilities: decision.choice.probabilities,
          choice: decision.selected_label,
          confidence: decision.confidence,
        )
        answers = query.decode(JSON.parse(answer.to_json))
        Crig::Decision::EvaluationResult(typeof(answers)).new(answers, MODEL)
      end

      # The models a route competes with: the default and every route's
      # target, each once.
      private def matched_targets(route : Route) : Array(ModelHandle)
        targets = [] of ModelHandle
        (@policy.routes.map(&.target) + [@policy.default_model]).each do |candidate|
          targets << candidate unless targets.any? { |model| same_target?(model, candidate) }
        end
        # The default is reported first, so a receipt reads it as the fallback.
        targets.reject! { |model| same_target?(model, @policy.default_model) }
        [@policy.default_model] + targets
      end

      private def default_decision(default_model : ModelHandle) : RouteDecision
        choice = Crig::Decision::ChoiceAnswer(String).new(
          label_of(default_model, [default_model]),
          {label_of(default_model, [default_model]) => 1.0},
          0.0,
        )
        RouteDecision.new(
          "default",
          default_model,
          [default_model],
          choice,
          "no route matched, so the default model answers",
          false,
        )
      end

      private def labels(models : Array(ModelHandle)) : Array(String)
        models.map { |model| label_of(model, models) }
      end

      # A handle's diagnostic label; an unlabeled handle is named by position
      # so a decision still says which model it means.
      private def label_of(model : ModelHandle, models : Array(ModelHandle)) : String
        model.label || "model-#{models.index(model) || 0}"
      end

      private def same_target?(a : ModelHandle, b : ModelHandle) : Bool
        label = a.label
        !label.nil? && label == b.label
      end

      private def prompt_text(prompt : Crig::Completion::Message | String) : String
        case prompt
        when String                    then prompt
        when Crig::Completion::Message then prompt.rag_text || ""
        else                                ""
        end
      end
    end
  end
end
