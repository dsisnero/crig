require "../completion/options/effort"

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
    end
  end
end
