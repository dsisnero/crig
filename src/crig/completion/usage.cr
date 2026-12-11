module Crig
  module Completion
    # A provider's reported token counters (upstream `completion::request`'s
    # `Usage`, which v0.44.0 moved out of `completion/mod.rs`). Every counter is
    # optional: a counter the provider did not send is `nil`, distinct from a
    # reported zero. Reproduced semantics: `total_tokens == input_tokens +
    # output_tokens` unless absent, and summing never turns a reported counter
    # into an unreported one. `#cost` is the provider's own figure when it reports
    # one and a catalog-priced estimate otherwise, and it is never derived from a
    # counter (nor a counter from it).
    struct Usage
      include JSON::Serializable
      include GetTokenUsage

      getter input_tokens : UInt64?
      getter output_tokens : UInt64?
      getter total_tokens : UInt64?
      getter cached_input_tokens : UInt64?
      getter cache_creation_input_tokens : UInt64?
      getter reasoning_tokens : UInt64?
      getter tool_use_prompt_tokens : UInt64?
      # What the turn cost in USD, when known (upstream `Usage::cost`). `nil` is
      # "not reported", distinct from a reported zero cost.
      getter cost : Cost?

      # Every counter is an unsigned token count, as upstream's `Option<u64>`
      # is: a provider's widest count is reportable, and a total that would
      # pass it saturates instead of wrapping (see `add_counter`).
      def initialize(
        @input_tokens : UInt64? = nil,
        @output_tokens : UInt64? = nil,
        @total_tokens : UInt64? = nil,
        @cached_input_tokens : UInt64? = nil,
        @cache_creation_input_tokens : UInt64? = nil,
        @reasoning_tokens : UInt64? = nil,
        @tool_use_prompt_tokens : UInt64? = nil,
        @cost : Cost? = nil,
      )
      end

      def token_usage : Usage?
        self
      end

      # Whether the provider reported anything at all — a counter or a cost,
      # reported zeros included (upstream `Usage::is_reported`, which compares
      # against the default). A side that reports nothing is the identity when
      # summing.
      # ameba:disable Naming/PredicateName
      def is_reported? : Bool
        !(@input_tokens.nil? &&
          @output_tokens.nil? &&
          @total_tokens.nil? &&
          @cached_input_tokens.nil? &&
          @cache_creation_input_tokens.nil? &&
          @reasoning_tokens.nil? &&
          @tool_use_prompt_tokens.nil? &&
          @cost.nil?)
      end

      # Set, or with `nil` clear, `#cost` (upstream's `cost` builder).
      def cost(value : Cost?) : self
        self.class.new(
          input_tokens: @input_tokens,
          output_tokens: @output_tokens,
          total_tokens: @total_tokens,
          cached_input_tokens: @cached_input_tokens,
          cache_creation_input_tokens: @cache_creation_input_tokens,
          reasoning_tokens: @reasoning_tokens,
          tool_use_prompt_tokens: @tool_use_prompt_tokens,
          cost: value,
        )
      end

      # Set, or with `nil` clear, `#input_tokens` (upstream's `input_tokens`
      # builder). Every token counter has its own, so a caller can correct one
      # on a copy without rebuilding the whole report.
      def input_tokens(tokens : UInt64?) : self
        with_token_count(input_tokens: tokens)
      end

      def output_tokens(tokens : UInt64?) : self
        with_token_count(output_tokens: tokens)
      end

      def total_tokens(tokens : UInt64?) : self
        with_token_count(total_tokens: tokens)
      end

      def cached_input_tokens(tokens : UInt64?) : self
        with_token_count(cached_input_tokens: tokens)
      end

      def cache_creation_input_tokens(tokens : UInt64?) : self
        with_token_count(cache_creation_input_tokens: tokens)
      end

      def reasoning_tokens(tokens : UInt64?) : self
        with_token_count(reasoning_tokens: tokens)
      end

      def tool_use_prompt_tokens(tokens : UInt64?) : self
        with_token_count(tool_use_prompt_tokens: tokens)
      end

      # A copy with one token counter replaced (or cleared), every other field
      # and the cost as they were.
      private def with_token_count(
        input_tokens : UInt64? = @input_tokens,
        output_tokens : UInt64? = @output_tokens,
        total_tokens : UInt64? = @total_tokens,
        cached_input_tokens : UInt64? = @cached_input_tokens,
        cache_creation_input_tokens : UInt64? = @cache_creation_input_tokens,
        reasoning_tokens : UInt64? = @reasoning_tokens,
        tool_use_prompt_tokens : UInt64? = @tool_use_prompt_tokens,
      ) : self
        self.class.new(
          input_tokens: input_tokens,
          output_tokens: output_tokens,
          total_tokens: total_tokens,
          cached_input_tokens: cached_input_tokens,
          cache_creation_input_tokens: cache_creation_input_tokens,
          reasoning_tokens: reasoning_tokens,
          tool_use_prompt_tokens: tool_use_prompt_tokens,
          cost: @cost,
        )
      end

      # Backward-compatible alias for `#is_reported?`.
      def has_values? : Bool
        is_reported?
      end

      def +(other : self) : self
        sum = self
        sum.add!(other)
        sum
      end

      # Token counters add where an unreported side adds nothing. A cost adds only
      # when both sides have one: a turn whose cost is unknown makes the sum
      # unknown, rather than too low. A side that reports nothing at all is the
      # identity, so a fold from a default keeps its first turn's cost (upstream
      # `AddAssign for Usage`).
      def add!(other : self) : self
        return self unless other.is_reported?

        unless is_reported?
          @input_tokens = other.input_tokens
          @output_tokens = other.output_tokens
          @total_tokens = other.total_tokens
          @cached_input_tokens = other.cached_input_tokens
          @cache_creation_input_tokens = other.cache_creation_input_tokens
          @reasoning_tokens = other.reasoning_tokens
          @tool_use_prompt_tokens = other.tool_use_prompt_tokens
          @cost = other.cost
          return self
        end

        @cost = if (lhs = @cost) && (rhs = other.cost)
                  lhs + rhs
                end
        @input_tokens = Usage.add_counter(@input_tokens, other.input_tokens)
        @output_tokens = Usage.add_counter(@output_tokens, other.output_tokens)
        @total_tokens = Usage.add_counter(@total_tokens, other.total_tokens)
        @cached_input_tokens = Usage.add_counter(@cached_input_tokens, other.cached_input_tokens)
        @cache_creation_input_tokens = Usage.add_counter(@cache_creation_input_tokens, other.cache_creation_input_tokens)
        @reasoning_tokens = Usage.add_counter(@reasoning_tokens, other.reasoning_tokens)
        @tool_use_prompt_tokens = Usage.add_counter(@tool_use_prompt_tokens, other.tool_use_prompt_tokens)
        self
      end

      # One stored counter, read from its token: a number that fits the unsigned
      # range, not a negative, a decimal or a numeric string (upstream's serde
      # derive reads `Option<u64>` the same way).
      # Sum two counters where an unreported side does not turn a reported one
      # into "unreported" (upstream `add_counter`). The sum saturates at the
      # unsigned maximum rather than wrapping, so two reported counts never
      # become a smaller one.
      def self.add_counter(lhs : UInt64?, rhs : UInt64?) : UInt64?
        return if lhs.nil? && rhs.nil?

        saturated((lhs || 0_u64), (rhs || 0_u64))
      end

      # `left + right`, stopping at the unsigned maximum (upstream's plain `+`
      # on `u64` panics in debug builds; saturating keeps the reported figure
      # monotone — documented divergence).
      def self.saturated(left : UInt64, right : UInt64) : UInt64
        sum = left.to_u128 + right.to_u128
        sum > UInt64::MAX.to_u128 ? UInt64::MAX : sum.to_u64
      end
    end
  end
end
