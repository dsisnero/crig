module Crig
  module Observe
    # A provider's cumulative usage snapshot for one attempt (upstream
    # `observe::adapter::AdapterUsage`, #2502): a missing, invalid or negative
    # count stays unknown, a present zero is a reported zero, and fields may
    # overlap (cached input is included in input where the provider does so).
    struct AdapterUsage
      # Input tokens, including cached input where the provider includes it.
      getter input_tokens : Int64?
      # Output candidate tokens, as reported by the provider.
      getter output_tokens : Int64?
      # Provider-reported total, not a sum of the other fields.
      getter total_tokens : Int64?
      # Cached input tokens, when reported.
      getter cached_input_tokens : Int64?
      # Reasoning tokens, when reported separately.
      getter reasoning_tokens : Int64?
      # Provider tool-use input tokens, when reported separately.
      getter tool_input_tokens : Int64?

      def initialize(
        @input_tokens : Int64? = nil,
        @output_tokens : Int64? = nil,
        @total_tokens : Int64? = nil,
        @cached_input_tokens : Int64? = nil,
        @reasoning_tokens : Int64? = nil,
        @tool_input_tokens : Int64? = nil,
      )
      end

      # The same snapshot for a rig usage value, keeping absent counters
      # absent.
      def self.from(usage : Crig::Completion::Usage) : self
        new(
          input_tokens: usage.input_tokens,
          output_tokens: usage.output_tokens,
          total_tokens: usage.total_tokens,
          cached_input_tokens: usage.cached_input_tokens,
          reasoning_tokens: usage.reasoning_tokens,
          tool_input_tokens: usage.tool_use_prompt_tokens,
        )
      end
    end
  end
end
