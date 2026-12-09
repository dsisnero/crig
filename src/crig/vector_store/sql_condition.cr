module Crig
  module VectorStore
    # One placeholder's byte range inside a condition (upstream's
    # `Range<usize>`, stored under the `start`/`end` keys serde gives a range).
    struct SqlPlaceholder
      getter start : Int32
      getter stop : Int32

      def initialize(@start : Int32, @stop : Int32)
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "start", @start
          json.field "end", @stop
        end
      end

      def self.new(pull : JSON::PullParser) : self
        object = JSON::Any.new(pull).as_h
        new(object["start"].as_i, object["end"].as_i)
      end

      def ==(other : self) : Bool
        @start == other.start && @stop == other.stop
      end
    end

    # SQL-style predicate plus its positional bind parameters. Backends choose
    # the placeholder token so the same filter can target Postgres or CQL.
    #
    # The condition records where each placeholder a constructor emitted sits,
    # so `#render_placeholders` rewrites them for a backend without touching a
    # key or [`raw`] text that happens to contain the same characters.
    struct SqlCondition(P)
      getter condition : String
      getter params : Array(P)
      # The ranges [`binary`], [`list`], [`range`] and [`between`] emitted, in
      # parameter order.
      getter placeholders : Array(SqlPlaceholder)

      def initialize(@condition : String = "", @params : Array(P) = [] of P, @placeholders : Array(SqlPlaceholder) = [] of SqlPlaceholder)
      end

      # Renders `<key> <op> <placeholder>` bound to a single parameter, e.g.
      # `price >= $`.
      def self.binary(key : String, operator : String, placeholder : String, value : P) : self
        text = "#{key} #{operator} "
        start = text.bytesize
        new(text + placeholder, [value], [SqlPlaceholder.new(start, start + placeholder.bytesize)])
      end

      # Renders `<key> <op> (<placeholder>, ...)` with one placeholder per value,
      # e.g. `id IN (?, ?)`.
      def self.list(key : String, operator : String, placeholder : String, values : Array(P)) : self
        text = String.build do |io|
          io << key << ' ' << operator << " ("
        end
        positions = [] of SqlPlaceholder
        values.size.times do |index|
          text += ", " if index > 0
          positions << SqlPlaceholder.new(text.bytesize, text.bytesize + placeholder.bytesize)
          text += placeholder
        end
        new(text + ')', values, positions)
      end

      # Renders `<key> >= <placeholder> AND <key> <= <placeholder>` bound to
      # `lo` then `hi`, e.g. `price >= ? AND price <= ?`.
      def self.range(key : String, placeholder : String, lo : P, hi : P) : self
        text = "#{key} >= "
        positions = [SqlPlaceholder.new(text.bytesize, text.bytesize + placeholder.bytesize)]
        text += "#{placeholder} AND #{key} <= "
        positions << SqlPlaceholder.new(text.bytesize, text.bytesize + placeholder.bytesize)
        new(text + placeholder, [lo, hi], positions)
      end

      # Renders `<key> between <placeholder> and <placeholder>` bound to `lo`
      # then `hi`, e.g. `price between ? and ?`.
      def self.between(key : String, placeholder : String, lo : P, hi : P) : self
        text = "#{key} between "
        positions = [SqlPlaceholder.new(text.bytesize, text.bytesize + placeholder.bytesize)]
        text += "#{placeholder} and "
        positions << SqlPlaceholder.new(text.bytesize, text.bytesize + placeholder.bytesize)
        new(text + placeholder, [lo, hi], positions)
      end

      # Wraps an already-rendered, parameterless condition such as `id is null`.
      # The text holds no placeholders, whatever characters it contains.
      def self.raw(condition : String) : self
        new(condition)
      end

      def and_(rhs : self) : self
        combine("AND", rhs)
      end

      def or_(rhs : self) : self
        combine("OR", rhs)
      end

      # Negates the condition as `NOT (condition)`, keeping its parameters.
      def not_ : self
        prefix = "NOT ("
        text = prefix + @condition + ')'
        self.class.new(text, @params, offset_placeholders(@placeholders, prefix.bytesize))
      end

      # The condition with the placeholder for parameter `i` (zero-based, in
      # `#params` order) replaced by the block's answer, e.g.
      # `render_placeholders { |i| "$#{i + 1}" }` for Postgres. Only tokens a
      # constructor emitted are replaced; keys and [`raw`] text are copied
      # verbatim.
      def render_placeholders(& : Int32 -> String) : String
        size = @condition.bytesize
        String.build do |io|
          copied = 0
          @placeholders.each_with_index do |position, index|
            # Ranges come from a constructor or a document; skip one that does
            # not fit the text rather than raise.
            next unless position.start >= copied && position.stop <= size

            io << @condition.byte_slice(copied, position.start - copied)
            io << yield index
            copied = position.stop
          end
          io << @condition.byte_slice(copied, size - copied)
        end
      end

      def into_parts : Tuple(String, Array(P))
        {@condition, @params}
      end

      private def combine(joiner : String, rhs : self) : self
        text = "(" + @condition
        positions = offset_placeholders(@placeholders, 1)
        text += ") #{joiner} ("
        positions += offset_placeholders(rhs.placeholders, text.bytesize)
        self.class.new(text + rhs.condition + ')', @params + rhs.params, positions)
      end

      private def offset_placeholders(positions : Array(SqlPlaceholder), offset : Int32) : Array(SqlPlaceholder)
        positions.map { |position| SqlPlaceholder.new(position.start + offset, position.stop + offset) }
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "condition", @condition
          json.field "params", @params
          json.field "placeholders" do
            json.array { @placeholders.each(&.to_json(json)) }
          end
        end
      end

      # A document reads back with its recorded ranges, so a restored condition
      # still renders only the placeholders its constructors emitted. A document
      # without the field (pre-v0.44) records none.
      def self.new(pull : JSON::PullParser) : self
        object = JSON::Any.new(pull).as_h
        condition = object["condition"].as_s
        params = Array(P).from_json(object["params"].to_json)
        positions = object["placeholders"]?.try(&.as_a?).try(&.map { |entry| SqlPlaceholder.from_json(entry.to_json) }) || [] of SqlPlaceholder
        new(condition, params, positions)
      end

      def ==(other : self) : Bool
        @condition == other.condition && @params == other.params && @placeholders == other.placeholders
      end
    end
  end
end
