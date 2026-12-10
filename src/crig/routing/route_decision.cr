require "json"
require "../decision/choice_answer"
require "../agent/model_handle"
require "./intent"

module Crig
  module Routing
    # What the chooser decided, before any provider call (Chronicle's
    # `RouteDecision`): the rule that matched, the model it selects, the
    # models it could have selected, and the evidence strength.
    #
    # The decision is also a typed decision answer — a `ChoiceAnswer(String)`
    # over the candidate labels — so a receipt reads the same way a Jev
    # choice answer does. The policy is certain of its choice (`1.0` on the
    # selected label), and `confidence` is the share of the winning rule's
    # keywords the prompt carried: the evidence, not a probability of
    # correctness.
    struct RouteDecision
      # The routing rule's reported name; "default" when none matched.
      getter rule : String
      # What the selected route serves, when it states an intent.
      getter intent : Intent?
      # The model that answers the prompt.
      getter selected : ModelHandle
      # The models this policy could have selected, the default first.
      getter candidates : Array(ModelHandle)
      # The decision as a typed answer over the candidate labels.
      getter choice : Crig::Decision::ChoiceAnswer(String)
      # Why this model was chosen, in one sentence.
      getter reason : String
      # Whether a rule matched (a default decision reports false).
      getter? routed : Bool

      def initialize(
        @rule : String,
        @selected : ModelHandle,
        @candidates : Array(ModelHandle),
        @choice : Crig::Decision::ChoiceAnswer(String),
        @reason : String,
        @routed : Bool,
        @intent : Intent? = nil,
      )
      end

      # The label the decision answer names.
      def selected_label : String
        @choice.choice
      end

      # The share of the winning rule's keywords the prompt carried.
      def confidence : Float64
        @choice.confidence
      end

      # The receipt, as a log line: labels and evidence, never a model itself.
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "rule", @rule
          json.field "intent", @intent.try(&.to_s)
          json.field "selected", selected_label
          json.field "candidates" do
            json.array { @candidates.each { |model| json.string(label_of(model)) } }
          end
          json.field "confidence", confidence
          json.field "routed", @routed
          json.field "reason", @reason
        end
      end

      def to_json : String
        JSON.build { |json| to_json(json) }
      end

      # A candidate's label, with a positional fallback for an unlabeled
      # handle.
      def label_of(model : ModelHandle) : String
        model.label || "model-#{@candidates.index(model) || 0}"
      end
    end
  end
end
