require "../completion/cost"
require "../completion/usage"

module Crig
  module Catalog
    # Prices in USD per million tokens (upstream `catalog::Pricing`).
    struct Pricing
      # Uncached input.
      getter input : Float64
      # Output, reasoning included.
      getter output : Float64
      # Input read from the cache, or nil when unknown.
      getter cache_read : Float64?
      # Input written to the cache, or nil when unknown.
      getter cache_write : Float64?

      def initialize(
        @input : Float64,
        @output : Float64,
        @cache_read : Float64? = nil,
        @cache_write : Float64? = nil,
      )
      end

      # What `usage` costs at these prices, or nil unless it reports both its
      # input and output tokens. Uncached input is the input tokens less those
      # read from and written to the cache; cache reads and writes with no price
      # of their own are charged at `#input`. Every cache write is charged at one
      # price, so a provider that bills longer retention higher costs more than
      # this says. It is the standard-tier list price of the tokens: the service
      # tier, long-context price tiers and hosted-tool fees (web search, code
      # execution) are not in it.
      def cost(usage : Completion::Usage) : Completion::Cost?
        input = usage.input_tokens
        output = usage.output_tokens
        return unless input && output

        read = usage.cached_input_tokens || 0_u64
        written = usage.cache_creation_input_tokens || 0_u64
        uncached = input > read + written ? input - read - written : 0_u64
        Completion::Cost.from_parts(
          price(uncached, @input),
          price(output, @output),
          price(read, @cache_read || @input),
          price(written, @cache_write || @input),
        )
      end

      # Token counts stay far below 2^53, so the conversion is exact.
      private def price(tokens : UInt64, per_million : Float64) : Float64
        tokens.to_f64 * per_million / 1_000_000.0
      end
    end
  end
end
