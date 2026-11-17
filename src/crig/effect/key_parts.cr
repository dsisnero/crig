module Crig
  module Effect
    # A handler key read by its grammar (upstream `effect::KeyParts`, #2538):
    # `owner/kind:label#generation`.
    #
    # `owner` needs a non-empty side either way round the **first** `/`; a
    # generation is canonical decimal digits after the **last** `#` (no leading
    # zeroes unless it is one digit, no overflow), and everything else stays
    # label text — so an odd key reads back and writes out unchanged.
    struct KeyParts
      # The program or host the key belongs to (`golden`, `host`).
      getter owner : String?
      # The family-shaped prefix of the name (`model`, `tool`, `retrieve`).
      getter kind : String?
      # The name proper: a model label, a tool name, `memory`, `note`.
      getter label : String
      # The disambiguating generation (`#2`): the same tool registered again
      # under a fresh key.
      getter generation : UInt64?

      def initialize(
        @owner : String? = nil,
        @kind : String? = nil,
        @label : String = "",
        @generation : UInt64? = nil,
      )
      end

      # Read `key` by the grammar.
      def self.parse(key : String) : self
        owner, rest = parse_owner(key)
        rest, generation = parse_generation(rest)
        kind, label = parse_kind(rest)
        new(owner, kind, label, generation)
      end

      # The parts as the key they came from.
      def to_key : HandlerKey
        HandlerKey.new(to_s)
      end

      def to_s(io : IO) : Nil
        if value = @owner
          io << value << '/'
        end
        if value = @kind
          io << value << ':'
        end
        io << @label
        if value = @generation
          io << '#' << value
        end
      end

      private def self.parse_owner(key : String) : {String?, String}
        head, separator, tail = key.partition('/')
        if !separator.empty? && !head.empty? && !tail.empty?
          {head, tail}
        else
          {nil, key}
        end
      end

      private def self.parse_generation(rest : String) : {String, UInt64?}
        head, separator, digits = rest.rpartition('#')
        return {rest, nil} if separator.empty? || head.empty?

        generation = canonical_generation(digits)
        return {rest, nil} unless generation

        {head, generation}
      end

      private def self.parse_kind(rest : String) : {String?, String}
        head, separator, tail = rest.partition(':')
        if !separator.empty? && !head.empty? && !tail.empty?
          {head, tail}
        else
          {nil, rest}
        end
      end

      # The suffix as a generation: canonical `u64` decimal digits after the
      # last `#`. Leading zeroes (beyond a lone `0`) and overflow stay label
      # text, so the key round-trips.
      private def self.canonical_generation(digits : String) : UInt64?
        return if digits.empty?
        return if digits.size > 1 && digits[0] == '0'
        return unless digits.each_char.all?(&.ascii_number?)

        digits.to_u64?
      end
    end
  end
end
