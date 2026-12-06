module Crig
  module Observe
    # A provider's cumulative usage snapshot for one attempt (upstream
    # `observe::adapter::AdapterUsage`, #2502): a missing, invalid or negative
    # count stays unknown, a present zero is a reported zero, and fields may
    # overlap (cached input is included in input where the provider does so).
    struct AdapterUsage
      # Input tokens, including cached input where the provider includes it.
      getter input_tokens : UInt64?
      # Output candidate tokens, as reported by the provider.
      getter output_tokens : UInt64?
      # Provider-reported total, not a sum of the other fields.
      getter total_tokens : UInt64?
      # Cached input tokens, when reported.
      getter cached_input_tokens : UInt64?
      # Reasoning tokens, when reported separately.
      getter reasoning_tokens : UInt64?
      # Provider tool-use input tokens, when reported separately.
      getter tool_input_tokens : UInt64?

      def initialize(
        @input_tokens : UInt64? = nil,
        @output_tokens : UInt64? = nil,
        @total_tokens : UInt64? = nil,
        @cached_input_tokens : UInt64? = nil,
        @reasoning_tokens : UInt64? = nil,
        @tool_input_tokens : UInt64? = nil,
      )
      end

      # The snapshot's wire form (upstream's derived serde): every counter is
      # written, null where the provider sent none, so a later snapshot
      # replaces the earlier one field for field.
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "input_tokens", @input_tokens
          json.field "output_tokens", @output_tokens
          json.field "total_tokens", @total_tokens
          json.field "cached_input_tokens", @cached_input_tokens
          json.field "reasoning_tokens", @reasoning_tokens
          json.field "tool_input_tokens", @tool_input_tokens
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        count = ->(key : String) { Crig::JSONUtils::Lenient.as_u64_lenient(value[key]?) }
        new(
          input_tokens: count.call("input_tokens"),
          output_tokens: count.call("output_tokens"),
          total_tokens: count.call("total_tokens"),
          cached_input_tokens: count.call("cached_input_tokens"),
          reasoning_tokens: count.call("reasoning_tokens"),
          tool_input_tokens: count.call("tool_input_tokens"),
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
