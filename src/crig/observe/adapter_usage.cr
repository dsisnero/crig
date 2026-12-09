require "json"
require "../provider_error"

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
    # wire form is strict, as the pin's derive is — an integer or null.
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

      # The snapshot as the pin's derived serde reads it: each counter is an
      # integer token or null, and anything else — a numeric string, a fraction,
      # a negative — is not a count and fails the trace rather than silently
      # reading as unknown. A count past the signed range keeps its exact value,
      # as `Option<u64>` does. A field the port does not know is ignored.
      def self.new(pull : JSON::PullParser) : self
        input_tokens : UInt64? = nil
        output_tokens : UInt64? = nil
        total_tokens : UInt64? = nil
        cached_input_tokens : UInt64? = nil
        reasoning_tokens : UInt64? = nil
        tool_input_tokens : UInt64? = nil

        pull.read_object do |key|
          case key
          when "input_tokens"        then input_tokens = count(pull, key)
          when "output_tokens"       then output_tokens = count(pull, key)
          when "total_tokens"        then total_tokens = count(pull, key)
          when "cached_input_tokens" then cached_input_tokens = count(pull, key)
          when "reasoning_tokens"    then reasoning_tokens = count(pull, key)
          when "tool_input_tokens"   then tool_input_tokens = count(pull, key)
          else                            pull.skip
          end
        end

        new(
          input_tokens: input_tokens,
          output_tokens: output_tokens,
          total_tokens: total_tokens,
          cached_input_tokens: cached_input_tokens,
          reasoning_tokens: reasoning_tokens,
          tool_input_tokens: tool_input_tokens,
        )
      end

      # One counter read from the parser's own token, so a full-width integer
      # keeps its exact value (`Int64` would not hold it).
      private def self.count(pull : JSON::PullParser, key : String) : UInt64?
        case pull.kind
        when .null?
          pull.read_null
          nil
        when .int?
          raw = pull.read_raw
          raw.to_u64? || raise Crig::ProviderError.response(
            "An adapter usage `#{key}` must be a non-negative integer, got #{raw}"
          )
        else
          raise Crig::ProviderError.response(
            "An adapter usage `#{key}` must be an integer"
          )
        end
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
