module Crig::JSONUtils
  # Lenient reads of a provider reply: each accessor answers nil, or an empty
  # array, for a field that is missing or of another type, and never fails
  # (upstream `json_utils::Lenient`). Decoders read replies through it, so a
  # field no block or finish needs can never fail a reply.
  #
  # ```
  # reply = JSON.parse(%({"id": "r1", "usage": {"input_tokens": "7"}, "output": null}))
  # Crig::JSONUtils::Lenient.str(reply, "id")                                                          # => "r1"
  # Crig::JSONUtils::Lenient.as_u64_lenient(Crig::JSONUtils::Lenient.at(reply, "/usage/input_tokens")) # => 7_u64
  # Crig::JSONUtils::Lenient.arr(reply, "output")                                                      # => [] of JSON::Any
  # ```
  module Lenient
    # An absent array reads as this one.
    EMPTY = [] of JSON::Any

    # The value at `key`; nil unless `value` is an object naming it.
    def self.get(value : JSON::Any?, key : String) : JSON::Any?
      value.try(&.as_h?).try(&.[key]?)
    end

    # The string at `key`.
    def self.str(value : JSON::Any?, key : String) : String?
      get(value, key).try(&.as_s?)
    end

    # The unsigned integer at `key`, from a number or a numeric string.
    def self.u64(value : JSON::Any?, key : String) : UInt64?
      as_u64_lenient(get(value, key))
    end

    # The integer at `key`, from a number or a numeric string.
    def self.i64(value : JSON::Any?, key : String) : Int64?
      held = get(value, key) || return
      if number = held.as_i64?
        number
      elsif text = held.as_s?
        text.strip.to_i64?
      end
    end

    # The number at `key`, from a number or a numeric string.
    def self.f64(value : JSON::Any?, key : String) : Float64?
      held = get(value, key) || return
      if number = held.as_f?
        number
      elsif text = held.as_s?
        text.strip.to_f64?
      end
    end

    # The boolean at `key`.
    def self.bool(value : JSON::Any?, key : String) : Bool?
      get(value, key).try(&.as_bool?)
    end

    # The object at `key`.
    def self.obj(value : JSON::Any?, key : String) : Hash(String, JSON::Any)?
      get(value, key).try(&.as_h?)
    end

    # The array at `key`, empty when absent or of another type.
    def self.arr(value : JSON::Any?, key : String) : Array(JSON::Any)
      get(value, key).try(&.as_a?) || EMPTY
    end

    # The value at a JSON pointer, nil for `null`. A pointer names object keys
    # and array indices, `~1` escaping a `/` and `~0` a `~`.
    def self.at(value : JSON::Any?, pointer : String) : JSON::Any?
      return unless value

      held = walk(value, pointer)
      held unless held.try(&.raw.nil?)
    end

    # [`at`] over a parsed object, without wrapping it in a value.
    def self.at(value : Hash(String, JSON::Any), pointer : String) : JSON::Any?
      at(JSON::Any.new(value), pointer)
    end

    # This value as an unsigned integer, from a number or a numeric string.
    # A negative or fractional number states no count; an integral float past
    # the unsigned range saturates at its maximum, as the pinned cast does.
    def self.as_u64_lenient(value : JSON::Any?) : UInt64?
      return unless value

      if integer = value.as_i64?
        integer >= 0 ? integer.to_u64 : nil
      elsif number = value.as_f?
        return unless number.finite? && number >= 0.0 && number.trunc == number

        number >= UInt64::MAX.to_f64 ? UInt64::MAX : number.to_u64
      elsif text = value.as_s?
        text.strip.to_u64?
      end
    end

    private def self.walk(value : JSON::Any, pointer : String) : JSON::Any?
      return value if pointer.empty?
      return unless pointer.starts_with?('/')

      held = value
      pointer.lchop('/').split('/').each do |token|
        key = token.gsub("~1", "/").gsub("~0", "~")
        found = case raw = held.raw
                when Hash
                  raw[key]?
                when Array
                  index = index_of(key)
                  index ? raw[index]? : nil
                end
        return unless found

        held = found
      end
      held
    end

    # A pointer's array index: unsigned and without a leading zero.
    private def self.index_of(token : String) : Int32?
      return if token.empty? || token.starts_with?('+')
      return if token.size > 1 && token.starts_with?('0')

      index = token.to_i64?
      index.to_i32 if index && index <= Int32::MAX
    end
  end
end
