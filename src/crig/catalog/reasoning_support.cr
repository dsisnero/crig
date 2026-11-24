require "../completion/options/effort"
require "../completion/options/reasoning"

module Crig
  module Catalog
    # The reasoning a model takes (upstream `catalog::ReasoningSupport`). A row
    # that marks a model as reasoning but lists no reasoning options (193 rows of
    # the built-in catalog, most of them gateway rows on HuggingFace, OpenRouter,
    # Venice and Bedrock) has no levels, no budget and cannot disable, so
    # `ModelSpec#validate` refuses every effort, every budget and `off` on it;
    # unlike `CacheSupport`, empty here does not mean unknown.
    struct ReasoningSupport
      # Whether the model reasons at all.
      getter? supported : Bool
      # The effort levels it takes, empty when it takes none.
      getter levels : Array(Completion::Options::Effort)
      # The reasoning-token budgets it takes, if it takes one.
      getter budget : Range(Int32, Int32)?
      # Whether a request can turn its reasoning off.
      getter? can_disable : Bool
      # The effort it uses when a request names none, if documented.
      getter default : Completion::Options::Effort?

      def initialize(
        @supported : Bool = false,
        @levels : Array(Completion::Options::Effort) = [] of Completion::Options::Effort,
        @budget : Range(Int32, Int32)? = nil,
        @can_disable : Bool = false,
        @default : Completion::Options::Effort? = nil,
      )
      end

      # Why the model cannot take `reasoning`, or nil when it can.
      def refusal(reasoning : Completion::Options::Reasoning) : String?
        case reasoning.kind
        in .off?    then off_refusal
        in .effort? then effort_refusal(reasoning)
        in .budget? then budget_refusal(reasoning)
        end
      end

      # A model that does not reason takes no `off` either; one that can be
      # turned off takes it.
      private def off_refusal : String?
        return if !@supported || @can_disable

        "reasoning cannot be turned off on this model"
      end

      private def effort_refusal(reasoning : Completion::Options::Reasoning) : String?
        return "the model does not reason" unless @supported

        effort = reasoning.effort || raise Completion::MessageError.new("A reasoning effort names its level")
        return if @levels.includes?(effort)
        return "the model takes a reasoning budget, not an effort level" if @levels.empty? && @budget
        return "the model takes no effort level" if @levels.empty?

        "the model has no `#{effort.to_wire}` effort level"
      end

      private def budget_refusal(reasoning : Completion::Options::Reasoning) : String?
        return "the model does not reason" unless @supported

        tokens = reasoning.tokens || raise Completion::MessageError.new("A reasoning budget names its token count")
        budget = @budget
        unless budget
          return "the model takes no reasoning budget" if @levels.empty?

          return "the model takes an effort level, not a reasoning budget"
        end
        return if budget.includes?(tokens)

        "the model takes a reasoning budget from #{budget.begin} to #{budget.end} tokens"
      end
    end
  end
end
