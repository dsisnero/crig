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

      # Report each part the source knew; an unknown part is omitted and
      # `total` is always written (upstream `skip_serializing_if = "Option::is_none"`).
      def to_json(json : JSON::Builder) : Nil
        json.object do
          write_part(json, "input", @input)
          write_part(json, "output", @output)
          write_part(json, "cache_read", @cache_read)
          write_part(json, "cache_write", @cache_write)
          json.field("total", @total)
        end
      end

      private def write_part(json : JSON::Builder, key : String, value : Float64?) : Nil
        json.field(key, value) if value
      end

      # A cost's parts are optional on the wire; its total is required, so a
      # document without one is not a cost.
      def self.new(pull : JSON::PullParser)
        input = nil
        output = nil
        cache_read = nil
        cache_write = nil
        total = nil

        pull.read_object do |key|
          case key
          when "input"       then input = read_number(pull)
          when "output"      then output = read_number(pull)
          when "cache_read"  then cache_read = read_number(pull)
          when "cache_write" then cache_write = read_number(pull)
          when "total"       then total = read_number(pull)
          else                    pull.skip
          end
        end

        raise JSON::ParseException.new("Cost: missing \"total\"", pull.line_number, pull.column_number) if total.nil?

        new(total: total, input: input, output: output, cache_read: cache_read, cache_write: cache_write)
      end

      # A price is a JSON number, and a whole one (`1`, `0`) is as valid as `1.0`.
      private def self.read_number(pull : JSON::PullParser) : Float64
        case pull.kind
        when .int?   then pull.read_int.to_f64
        when .float? then pull.read_float
        else
          raise JSON::ParseException.new("Cost: expected a number", pull.line_number, pull.column_number)
        end
      end
    end
  end
end
