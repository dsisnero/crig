module Crig
  module VectorStore
    module SearchFilter(V)
    end

    class FilterError < Exception
      include JSON::Serializable

      getter kind : String
      getter expected : String?
      getter got : String?
      getter field : String?
      getter condition : String?
      getter detail : String?

      def initialize(
        @kind : String,
        @expected : String? = nil,
        @got : String? = nil,
        @field : String? = nil,
        @condition : String? = nil,
        @detail : String? = nil,
      )
        super(build_message)
      end

      def self.expected(expected : String, got : String) : self
        new("expected", expected: expected, got: got)
      end

      def self.type_error(detail : String) : self
        new("type_error", detail: detail)
      end

      def self.missing_field(field : String) : self
        new("missing_field", field: field)
      end

      def self.must(field : String, condition : String) : self
        new("must", field: field, condition: condition)
      end

      def self.serialization(detail : String) : self
        new("serialization", detail: detail)
      end

      private def build_message : String
        case @kind
        when "expected"
          "Expected: #{@expected}, got: #{@got}"
        when "type_error"
          "Cannot compile '#{@detail}' to the backend's filter type"
        when "missing_field"
          "Missing field '#{@field}'"
        when "must"
          "'#{@field}' must #{@condition}"
        when "serialization"
          "Filter serialization failed: #{@detail}"
        else
          @detail || @kind
        end
      end
    end

    class Filter(V)
      include SearchFilter(V)

      enum Kind
        Eq
        Gt
        Lt
        And
        Or
      end

      getter kind : Kind
      getter key : String?
      getter value : V?
      getter lhs : Filter(V)?
      getter rhs : Filter(V)?

      def initialize(
        @kind : Kind,
        @key : String? = nil,
        @value : V? = nil,
        @lhs : Filter(V)? = nil,
        @rhs : Filter(V)? = nil,
      )
      end

      def self.eq(key : String | Symbol, value : V) : self
        new(Kind::Eq, key: key.to_s, value: value)
      end

      def self.gt(key : String | Symbol, value : V) : self
        new(Kind::Gt, key: key.to_s, value: value)
      end

      def self.lt(key : String | Symbol, value : V) : self
        new(Kind::Lt, key: key.to_s, value: value)
      end

      def and_(rhs : Filter(V)) : self
        self.class.new(Kind::And, lhs: self, rhs: rhs)
      end

      def or_(rhs : Filter(V)) : self
        self.class.new(Kind::Or, lhs: self, rhs: rhs)
      end

      def self.from_json(payload : String | IO) : self
        from_json_value(JSON.parse(payload))
      end

      # The type's wire form (upstream's derived serde): **externally tagged with
      # tuple variants**, so a leaf is `{"eq": ["key", value"]}` and a
      # composition `{"and": [lhs, rhs]}`.
      def self.from_json_value(value : JSON::Any) : self
        pair = tag_pair(value)
        case name = pair[0]
        when "eq", "gt", "lt"
          arguments = pair[1].as_a?
          raise FilterError.type_error("A leaf filter needs its key and value") if arguments.nil? || arguments.size != 2

          key = arguments[0].as_s? || raise FilterError.type_error("A filter key must be a string")
          leaf = leaf_value_from(arguments[1])
          case name
          when "eq" then eq(key, leaf)
          when "gt" then gt(key, leaf)
          else           lt(key, leaf)
          end
        when "and", "or"
          arguments = pair[1].as_a?
          raise FilterError.type_error("A composed filter needs both sides") if arguments.nil? || arguments.size != 2

          lhs = from_json_value(arguments[0])
          rhs = from_json_value(arguments[1])
          name == "and" ? lhs.and_(rhs) : lhs.or_(rhs)
        else
          raise FilterError.type_error("Unknown filter kind: #{name.inspect}")
        end
      end

      private def self.leaf_value_from(value : JSON::Any) : V
        {% if V == JSON::Any %}
          value
        {% elsif V == Nil %}
          nil
        {% else %}
          V.from_json(value.to_json)
        {% end %}
      end

      # The tag and its tuple from an externally tagged filter document: exactly
      # one key, whose value is the two-element tuple every variant spells.
      private def self.tag_pair(value : JSON::Any) : Tuple(String, JSON::Any)
        hash = value.as_h? || raise FilterError.type_error("A filter must be a JSON object")
        raise FilterError.type_error("A filter needs exactly one tag") unless hash.size == 1

        name, tuple = hash.first
        {name, tuple}
      end

      # The wire form (upstream's derived serde): the tag over the tuple, with a
      # leaf writing its key and value and a composition its two sides.
      def to_json(json : JSON::Builder) : Nil
        json.object do
          case @kind
          in .eq?
            json.field "eq" { write_leaf(json, scalar_key, leaf_value) }
          in .gt?
            json.field "gt" { write_leaf(json, scalar_key, leaf_value) }
          in .lt?
            json.field "lt" { write_leaf(json, scalar_key, leaf_value) }
          in .and?
            json.field "and" do
              json.array do
                left_filter.to_json(json)
                right_filter.to_json(json)
              end
            end
          in .or?
            json.field "or" do
              json.array do
                left_filter.to_json(json)
                right_filter.to_json(json)
              end
            end
          end
        end
      end

      private def write_leaf(json : JSON::Builder, key : String, value : V) : Nil
        json.array do
          json.string(key)
          value.to_json(json)
        end
      end

      def satisfies(value : JSON::Any) : Bool
        case @kind
        when Kind::Eq
          values_equal?(document_value(value), json_value)
        when Kind::Gt
          compare_pair(document_value(value), json_value) == 1
        when Kind::Lt
          compare_pair(document_value(value), json_value) == -1
        when Kind::And
          left_filter.satisfies(value) && right_filter.satisfies(value)
        when Kind::Or
          left_filter.satisfies(value) || right_filter.satisfies(value)
        else
          false
        end
      end

      # Converts every leaf value while preserving the filter tree. Crystal
      # exceptions from the conversion block are deliberately allowed to
      # propagate, which is the synchronous equivalent of Rust's Result API.
      def try_interpret(&converter : V -> W) : Filter(W) forall W
        try_interpret(converter)
      end

      def try_interpret(converter : Proc(V, W)) : Filter(W) forall W
        case @kind
        when Kind::Eq
          Filter(W).eq(scalar_key, converter.call(leaf_value))
        when Kind::Gt
          Filter(W).gt(scalar_key, converter.call(leaf_value))
        when Kind::Lt
          Filter(W).lt(scalar_key, converter.call(leaf_value))
        when Kind::And
          left_filter.try_interpret(converter).and_(right_filter.try_interpret(converter))
        when Kind::Or
          left_filter.try_interpret(converter).or_(right_filter.try_interpret(converter))
        else
          raise FilterError.type_error("unknown filter kind")
        end
      end

      def interpret(& : V -> W) : Filter(W) forall W
        try_interpret { |value| yield value }
      end

      private def document_value(document : JSON::Any) : JSON::Any?
        document.as_h?.try(&.[scalar_key]?)
      end

      private def json_value : JSON::Any
        @value.as?(JSON::Any) || raise FilterError.type_error("non-JSON filter value")
      end

      private def leaf_value : V
        @value || raise FilterError.missing_field("value")
      end

      private def scalar_key : String
        @key || raise FilterError.missing_field("key")
      end

      private def left_filter : Filter(V)
        @lhs || raise FilterError.missing_field("lhs")
      end

      private def right_filter : Filter(V)
        @rhs || raise FilterError.missing_field("rhs")
      end

      private def values_equal?(left : JSON::Any?, right : JSON::Any) : Bool
        return false unless left

        lraw = left.raw
        rraw = right.raw
        case {lraw, rraw}
        when {Int64, Float64}
          lraw.to_f64 == rraw
        when {Float64, Int64}
          lraw == rraw.to_f64
        else
          left == right
        end
      end

      private def compare_pair(left : JSON::Any?, right : JSON::Any) : Int32?
        return unless left

        lraw = left.raw
        rraw = right.raw

        case {lraw, rraw}
        when {Int64, Int64}
          lraw <=> rraw
        when {Float64, Float64}
          lraw <=> rraw
        when {Int64, Float64}
          lraw.to_f64 <=> rraw
        when {Float64, Int64}
          lraw <=> rraw.to_f64
        when {String, String}
          lraw <=> rraw
        when {Bool, Bool}
          (lraw ? 1 : 0) <=> (rraw ? 1 : 0)
        when {Nil, Nil}
          0
        end
      end
    end

    # Request payload for vector search backends.
    # Use `VectorSearchRequest.builder` for the fluent builder-style API.
    struct VectorSearchRequest(F)
      getter query : String
      getter samples : UInt64
      getter threshold : Float64?
      getter additional_params : JSON::Any?
      getter filter : F?

      def initialize(
        @query : String,
        @samples : UInt64,
        @threshold : Float64? = nil,
        @additional_params : JSON::Any? = nil,
        @filter : F? = nil,
      )
      end

      # Create a fluent vector-search request builder.
      def self.builder : VectorSearchRequestBuilder(F)
        VectorSearchRequestBuilder(F).new
      end

      def self.from_json(payload : String | IO) : self
        from_json_value(JSON.parse(payload))
      end

      # The request's wire form (upstream's derived serde): every field, null
      # where absent, with the filter in its own tagged shape.
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "query", @query
          json.field "samples", @samples
          json.field "threshold", @threshold
          json.field "additional_params" do
            if params = @additional_params
              params.to_json(json)
            else
              json.null
            end
          end
          json.field "filter" do
            if filter = @filter
              filter.to_json(json)
            else
              json.null
            end
          end
        end
      end

      def self.from_json_value(value : JSON::Any) : self
        hash = value.as_h
        query = hash["query"].as_s
        samples = hash["samples"].as_i64.to_u64
        # A field the document carries as `null` is absent, as an `Option` reads
        # it: the request writes every field, so a read-back sees all of them.
        threshold = present(hash["threshold"]?).try do |entry|
          case raw = entry.raw
          when Nil     then raise FilterError.type_error("A threshold must be a number")
          when Float64 then raw
          when Int64   then raw.to_f64
          else              raise FilterError.type_error("A threshold must be a number")
          end
        end
        additional_params = present(hash["additional_params"]?)
        filter = present(hash["filter"]?).try do |entry|
          {% if F == JSON::Any %}
            entry
          {% elsif F == Nil %}
            nil
          {% else %}
            F.from_json(entry.to_json)
          {% end %}
        end

        new(
          query,
          samples,
          threshold: threshold,
          additional_params: additional_params,
          filter: filter,
        )
      end

      private def self.present(value : JSON::Any?) : JSON::Any?
        return if value.nil? || value.raw.nil?

        value
      end

      def map_filter(& : F -> T) : VectorSearchRequest(T) forall T
        mapped_filter = @filter.try { |value| yield value }
        VectorSearchRequest(T).new(
          @query,
          @samples,
          threshold: @threshold,
          additional_params: @additional_params,
          filter: mapped_filter,
        )
      end

      def try_map_filter(& : F -> T) : VectorSearchRequest(T) forall T
        mapped_filter = @filter.try { |value| yield value }
        VectorSearchRequest(T).new(
          @query,
          @samples,
          threshold: @threshold,
          additional_params: @additional_params,
          filter: mapped_filter,
        )
      end
    end

    # Builder for vector search requests. This is the standard way retrieval and
    # tool-server code construct top-N search operations.
    struct VectorSearchRequestBuilder(F)
      getter query_value : String?
      getter samples_value : UInt64?
      getter threshold_value : Float64?
      getter additional_params_value : JSON::Any?
      getter filter_value : F?

      def initialize(
        @query_value : String? = nil,
        @samples_value : UInt64? = nil,
        @threshold_value : Float64? = nil,
        @additional_params_value : JSON::Any? = nil,
        @filter_value : F? = nil,
      )
      end

      def query(query : String) : self
        self.class.new(query, @samples_value, @threshold_value, @additional_params_value, @filter_value)
      end

      def samples(samples : UInt64 | Int32 | Int64) : self
        self.class.new(@query_value, samples.to_u64, @threshold_value, @additional_params_value, @filter_value)
      end

      def threshold(threshold : Float32 | Float64) : self
        self.class.new(@query_value, @samples_value, threshold.to_f64, @additional_params_value, @filter_value)
      end

      # Replaces the backend-specific parameters. Any JSON value is accepted
      # without validation (upstream `additional_params`): the backend decides
      # what it means.
      def additional_params(params : JSON::Any) : self
        self.class.new(@query_value, @samples_value, @threshold_value, params, @filter_value)
      end

      def filter(filter : F) : self
        self.class.new(@query_value, @samples_value, @threshold_value, @additional_params_value, filter)
      end

      def build : VectorSearchRequest(F)
        query = @query_value
        raise BuilderError.new("`query` is a required variable for building a vector search request") unless query

        samples = @samples_value
        raise BuilderError.new("`samples` is a required variable for building a vector search request") unless samples

        VectorSearchRequest(F).new(
          query,
          samples,
          threshold: @threshold_value,
          additional_params: @additional_params_value,
          filter: @filter_value,
        )
      end
    end
  end
end
