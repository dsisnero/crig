require "json"

module Crig::Completion
  # The pin's FNV-1a hash of sorted JSON, persisted as sixteen hex digits.
  # Canonicalization reads numeric tokens directly so UInt64 never passes
  # through JSON::Any's Int64/Float64 representation.
  struct Fingerprint
    OFFSET = 0xcbf2_9ce4_8422_2325_u64
    PRIME  = 0x0000_0100_0000_01b3_u64

    private def initialize(@value : UInt64)
    end

    def self.of(value) : self
      canonical = canonical_json(JSON::PullParser.new(value.to_json))
      hash = OFFSET
      canonical.each_byte { |byte| hash = (hash ^ byte.to_u64) &* PRIME }
      new(hash)
    rescue JSON::Error
      new(OFFSET)
    end

    def to_json(json : JSON::Builder) : Nil
      json.string(@value.to_s(16).rjust(16, '0'))
    end

    def self.new(pull : JSON::PullParser) : self
      text = pull.read_string
      value = text.to_u64?(16, whitespace: false)
      pull.raise "a fingerprint is 16 hex digits" unless value
      new(value)
    end

    def_equals_and_hash @value

    private def self.canonical_json(pull : JSON::PullParser) : String
      case pull.kind
      when .begin_object?
        fields = {} of String => String
        pull.read_object { |key| fields[key] = canonical_json(pull) }
        "{" + fields.keys.sort!.map { |key| key.to_json + ":" + fields[key] }.join(",") + "}"
      when .begin_array?
        items = [] of String
        pull.read_array { items << canonical_json(pull) }
        "[" + items.join(",") + "]"
      when .float?
        canonical_float(pull.read_float)
      when .int?
        # serde_json parses integer-spelled negative zero as a float too.
        raw = pull.read_raw
        raw == "-0" ? "-0.0" : raw
      else
        pull.read_raw
      end
    end

    private def self.canonical_float(value : Float64) : String
      return "-0.0" if value.zero? && (1.0 / value).negative?
      if value.trunc == value
        if 0 <= value && value < 18446744073709551616.0
          return value.to_u64.to_s
        elsif -9223372036854775808.0 <= value && value < 0
          return value.to_i64.to_s
        end
      end
      format_float(value)
    end

    private def self.format_float(value : Float64) : String
      # Both printers use shortest round-tripping digits, but Crystal's
      # scientific threshold and trailing .0 differ from serde_json's Ryū.
      mantissa, _, exponent = value.abs.to_s.partition('e')
      integer, _, fraction = mantissa.partition('.')
      digits = integer + fraction
      point = integer.size + (exponent.empty? ? 0 : exponent.to_i)
      while digits.starts_with?('0')
        digits = digits[1..]
        point -= 1
      end
      digits = digits.rstrip('0')
      number = if -5 < point && point <= 0
                 "0." + "0" * -point + digits
               elsif 0 < point && point <= 16
                 if point >= digits.size
                   digits + "0" * (point - digits.size) + ".0"
                 else
                   digits[0, point] + "." + digits[point..]
                 end
               else
                 tail = digits.size > 1 ? "." + digits[1..] : ""
                 digits[0].to_s + tail + "e" + (point > 0 ? "+" : "") + (point - 1).to_s
               end
      value.negative? ? "-" + number : number
    end
  end
end
