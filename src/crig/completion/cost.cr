module Crig
  module Completion
    # What one or more turns cost, in USD (upstream `completion::request`'s
    # `Cost`, v0.44.0). `total` is what was charged.
    #
    # A part is `nil` when its source does not give it: a provider that reports
    # only a total leaves every part `nil`, and one that reports input and output
    # leaves the cache parts `nil`. A part is never filled with a placeholder
    # zero, a `nil` part is left out when serialized, and an absent one reads back
    # as `nil`. Summing keeps a part only when every side has it; the total always
    # sums. A catalog-priced cost (`Catalog::Pricing`) has every part set, and
    # prices a cache rate the catalog does not list at the input rate.
    #
    # The wire form is the pin's derive: the parts are omitted when unknown and
    # `total` is always written, because the pin's `total` is a plain `f64` — so
    # a document without one is not a cost and fails to parse.
    struct Cost
      include JSON::Serializable

      # Uncached input.
      getter input : Float64?
      # Output tokens, reasoning included.
      getter output : Float64?
      # Input tokens read from a cache.
      getter cache_read : Float64?
      # Input tokens written to a cache.
      getter cache_write : Float64?
      # The whole charge.
      getter total : Float64

      def initialize(
        @total : Float64 = 0.0,
        @input : Float64? = nil,
        @output : Float64? = nil,
        @cache_read : Float64? = nil,
        @cache_write : Float64? = nil,
      )
      end

      # A cost split into its parts, each known; `total` is their sum.
      def self.from_parts(
        input : Float64,
        output : Float64,
        cache_read : Float64,
        cache_write : Float64,
      ) : self
        new(
          total: input + output + cache_read + cache_write,
          input: input,
          output: output,
          cache_read: cache_read,
          cache_write: cache_write,
        )
      end

      # A cost known only as its total; every part is `nil`.
      def self.from_total(total : Float64) : self
        new(total: total)
      end

      # Set, or with `nil` clear, `#input`. `#total` is left as it is.
      def input(value : Float64?) : self
        replacing(input: value)
      end

      # Set, or with `nil` clear, `#output`. `#total` is left as it is.
      def output(value : Float64?) : self
        replacing(output: value)
      end

      # Set, or with `nil` clear, `#cache_read`. `#total` is left as it is.
      def cache_read(value : Float64?) : self
        replacing(cache_read: value)
      end

      # Set, or with `nil` clear, `#cache_write`. `#total` is left as it is.
      def cache_write(value : Float64?) : self
        replacing(cache_write: value)
      end

      # A copy with one part replaced (Crystal has no `copy_with`, and `with`
      # is a keyword).
      private def replacing(
        input : Float64? = @input,
        output : Float64? = @output,
        cache_read : Float64? = @cache_read,
        cache_write : Float64? = @cache_write,
      ) : self
        self.class.new(
          total: @total,
          input: input,
          output: output,
          cache_read: cache_read,
          cache_write: cache_write,
        )
      end

      # The sum of two costs: `#total` always adds, a part adds only when both
      # sides know it (an unknown part summed with a known one stays unknown
      # rather than understating the charge).
      def +(other : self) : self
        self.class.new(
          total: @total + other.total,
          input: Cost.add_part(@input, other.input),
          output: Cost.add_part(@output, other.output),
          cache_read: Cost.add_part(@cache_read, other.cache_read),
          cache_write: Cost.add_part(@cache_write, other.cache_write),
        )
      end

      def self.add_part(lhs : Float64?, rhs : Float64?) : Float64?
        return if lhs.nil? || rhs.nil?

        lhs + rhs
      end
    end
  end
end
