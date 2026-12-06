require "./json_utils/partial_object"
require "./json_utils/partial_arguments"

module Crig
  module JSONUtils
    def self.empty_or_none(value : String?) : Bool
      value.nil? || value.empty?
    end

    def self.deserialize_json_string_or_value(raw : String) : String?
      return if raw.strip.empty?

      value = JSON.parse(raw)
      inner = value.raw

      case inner
      when Nil    then nil
      when String then inner
      else             JSONUtils.value_to_json_string(value)
      end
    rescue JSON::ParseException
      nil
    end

    # Compact JSON with object keys in lexicographic order at every depth and
    # array order retained (upstream `json_utils::to_canonical_string`).
    #
    # The property it exists to guarantee: identical content encodes to identical
    # bytes however the objects were built. Crystal's `Hash` iterates in insertion
    # order, so without this a request carrying the same parameters built in
    # another order would send a different wire prefix — a permanent prompt-cache
    # miss, and a recorded request that will not replay.
    def self.to_canonical_string(value : JSON::Any) : String
      canonical(value).to_json
    end

    private def self.canonical(value : JSON::Any) : JSON::Any
      case raw = value.raw
      when Hash
        sorted = {} of String => JSON::Any
        raw.keys.sort!.each { |key| sorted[key] = canonical(raw[key]) }
        JSON::Any.new(sorted)
      when Array
        JSON::Any.new(raw.map { |item| canonical(item) })
      else
        value
      end
    end

    def self.merge(a : JSON::Any, b : JSON::Any) : JSON::Any
      left = a.as_h?
      right = b.as_h?
      return a unless left && right

      merged = left.dup
      right.each do |key, value|
        merged[key] = value
      end
      JSON.parse(merged.to_json)
    end

    def self.merge_inplace(a : JSON::Any, b : JSON::Any) : Nil
      left = a.as_h?
      right = b.as_h?
      return unless left && right

      right.each do |key, value|
        left[key] = value
      end
    end

    def self.value_to_json_string(value : JSON::Any) : String
      value.raw.is_a?(String) ? value.as_s : value.to_json
    end

    def self.parse_tool_arguments(arguments : String) : JSON::Any
      return JSON.parse(%({})) if arguments.strip.empty?

      JSON.parse(arguments)
    end

    # `text` read as JSON, with an integer token that does not fit the signed
    # range kept as its exact decimal string (upstream's `serde_json::Value`
    # holds `u64`; Crystal's `JSON::Any` holds `Int64`, so the full-width value
    # is kept as the digits its wire stated and a reader that accepts numeric
    # strings — `#lenient_u64`, a provider's offset reader — reads it back
    # exactly). Every other token, and every integer the signed range holds, is
    # read as usual.
    def self.parse_full_width(text : String) : JSON::Any
      parse_full_width(JSON::PullParser.new(text))
    end

    private def self.parse_full_width(pull : JSON::PullParser) : JSON::Any
      case pull.kind
      when .begin_object?
        object = {} of String => JSON::Any
        pull.read_object { |key| object[key] = parse_full_width(pull) }
        JSON::Any.new(object)
      when .begin_array?
        array = [] of JSON::Any
        pull.read_array { array << parse_full_width(pull) }
        JSON::Any.new(array)
      when .int?
        raw = pull.read_raw
        JSON::Any.new(raw.to_i64? || raw)
      else
        JSON::Any.new(pull)
      end
    end

    # An unsigned integer read from `value`, which may be a number or a numeric
    # string (upstream `json_utils::Lenient::as_u64_lenient`). Absent, negative,
    # fractional and non-numeric values read as none; an integral float past the
    # unsigned range saturates at its maximum, as the pinned cast does.
    def self.lenient_u64(value : JSON::Any?) : UInt64?
      return unless value

      if index = value.as_i64?
        index >= 0 ? index.to_u64 : nil
      elsif number = value.as_f?
        return unless number.finite? && number >= 0.0 && number.trunc == number

        number >= UInt64::MAX.to_f64 ? UInt64::MAX : number.to_u64
      elsif text = value.as_s?
        text.strip.to_u64?
      end
    end

    # A float read from `value`, which may be a number or a numeric string
    # (upstream `json_utils::Lenient::f64`). Absent and non-numeric values read
    # as none.
    def self.lenient_f64(value : JSON::Any?) : Float64?
      return unless value

      if number = value.as_f?
        number
      elsif text = value.as_s?
        text.strip.to_f64?
      end
    end

    module StringifiedJSON
      def self.to_json(value : JSON::Any, json : JSON::Builder) : Nil
        json.string(value.to_json)
      end

      def self.from_json(pull : JSON::PullParser) : JSON::Any
        string = pull.read_string
        return JSON.parse(%({})) if string.strip.empty?

        JSON.parse(string)
      end

      def self.deserialize_maybe_stringified(pull : JSON::PullParser) : JSON::Any
        case pull.kind
        when .string?
          Crig::JSONUtils.parse_tool_arguments(pull.read_string)
        else
          JSON::Any.new(pull)
        end
      end
    end

    module StringOrVecConverter(T)
      def self.from_json(pull : JSON::PullParser) : Array(T)
        case pull.kind
        when .begin_array?
          Array(T).new(pull)
        when .string?
          val = pull.read_string
          [convert(val)].as(Array(T))
        when .int?
          val = pull.read_int
          [convert(val)].as(Array(T))
        when .float?
          val = pull.read_float
          [convert(val)].as(Array(T))
        else
          Array(T).new(pull)
        end
      end

      private def self.convert(val : String) : T
        {% if T == String %}
          val
        {% else %}
          T.new(val)
        {% end %}
      end

      private def self.convert(val : Int64) : T
        {% if T == String %}
          val.to_s
        {% else %}
          T.new(val)
        {% end %}
      end

      private def self.convert(val : Float64) : T
        {% if T == String %}
          val.to_s
        {% else %}
          T.new(val)
        {% end %}
      end

      def self.to_json(value : Array(T), json : JSON::Builder) : Nil
        value.to_json(json)
      end
    end

    module NullOrDefault(T)
      def self.from_json(pull : JSON::PullParser) : T
        if pull.kind.null?
          pull.read_null
          T.from_json(%({}))
        else
          T.new(pull)
        end
      end

      def self.to_json(value : T, json : JSON::Builder) : Nil
        value.to_json(json)
      end
    end

    module NullOrVecConverter(T)
      def self.from_json(pull : JSON::PullParser) : Array(T)
        if pull.kind.null?
          pull.read_null
          [] of T
        else
          Array(T).new(pull)
        end
      end

      def self.to_json(value : Array(T), json : JSON::Builder) : Nil
        value.to_json(json)
      end
    end
  end
end
