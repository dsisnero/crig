require "json"

module Crig
  module Observe
    # A provider's cumulative usage snapshot for one attempt (upstream
    # `observe::adapter::AdapterUsage`, #2502): missing, invalid or negative
    # counts remain unknown, a present zero is a reported zero, and fields may
    # overlap (cached input is included in input where the provider does so).
    # Never sum fields to invent a total; a later snapshot replaces the earlier
    # one, unknown fields included.
    #
    # A projector reads a provider payload by its own rule; the snapshot's own
    # wire form is the pin's derive — an integer token or null, never a string —
    # which `JSON::Serializable` gives with each counter emitted as null when
    # unknown. `UInt64?` holds a count past the signed range exactly.
    struct AdapterUsage
      include JSON::Serializable

      # Input tokens, including cached input where the provider includes it.
      @[JSON::Field(emit_null: true)]
      getter input_tokens : UInt64?
      # Output candidate tokens, as reported by the provider.
      @[JSON::Field(emit_null: true)]
      getter output_tokens : UInt64?
      # Provider-reported total, not a sum of the other fields.
      @[JSON::Field(emit_null: true)]
      getter total_tokens : UInt64?
      # Cached input tokens, when reported.
      @[JSON::Field(emit_null: true)]
      getter cached_input_tokens : UInt64?
      # Reasoning tokens, when reported separately.
      @[JSON::Field(emit_null: true)]
      getter reasoning_tokens : UInt64?
      # Provider tool-use input tokens, when reported separately.
      @[JSON::Field(emit_null: true)]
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
