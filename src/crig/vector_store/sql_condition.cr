module Crig
  module VectorStore
    # SQL-style predicate plus its positional bind parameters. Backends choose
    # the placeholder token so the same filter can target Postgres or CQL.
    struct SqlCondition(P)
      getter condition : String
      getter params : Array(P)

      def initialize(@condition : String = "", @params : Array(P) = [] of P)
      end

      def self.binary(key : String, operator : String, placeholder : String, value : P) : self
        new("#{key} #{operator} #{placeholder}", [value])
      end

      def self.list(key : String, operator : String, placeholder : String, values : Array(P)) : self
        new("#{key} #{operator} (#{Array.new(values.size, placeholder).join(", ")})", values)
      end

      def self.raw(condition : String) : self
        new(condition)
      end

      def and_(rhs : self) : self
        combine("AND", rhs)
      end

      def or_(rhs : self) : self
        combine("OR", rhs)
      end

      def not_ : self
        self.class.new("NOT (#{@condition})", @params)
      end

      def into_parts : Tuple(String, Array(P))
        {@condition, @params}
      end

      private def combine(joiner : String, rhs : self) : self
        self.class.new("(#{@condition}) #{joiner} (#{rhs.condition})", @params + rhs.params)
      end
    end
  end
end
