require "./effect_family"
require "./handler_key"

module Crig
  module Effect
    # One difference between two rows (upstream `effect::RowDiff`, #2538).
    #
    # A tagged Rust enum becomes a kind-tagged struct here; `#missing?`,
    # `#extra?` and `#family?` read the kind back.
    struct RowDiff
      enum Kind
        # The other row lacks this entry.
        Missing
        # The other row has an entry this one lacks.
        Extra
        # Both rows name the key, as different families.
        Family
      end

      getter kind : Kind
      getter key : HandlerKey
      getter family : EffectFamily?
      getter this_family : EffectFamily?
      getter other_family : EffectFamily?

      def initialize(
        @kind : Kind,
        @key : HandlerKey,
        @family : EffectFamily? = nil,
        @this_family : EffectFamily? = nil,
        @other_family : EffectFamily? = nil,
      )
      end

      # The other row lacks this key.
      def self.missing(key : HandlerKey, family : EffectFamily) : self
        new(Kind::Missing, key, family: family)
      end

      # The other row has this key and this one does not.
      def self.extra(key : HandlerKey, family : EffectFamily) : self
        new(Kind::Extra, key, family: family)
      end

      # Both rows name the key, as different families.
      def self.family(key : HandlerKey, this_family : EffectFamily, other_family : EffectFamily) : self
        new(Kind::Family, key, this_family: this_family, other_family: other_family)
      end

      def to_s(io : IO) : Nil
        case @kind
        in .missing?
          io << '`' << @key << "` (" << @family << ") is missing"
        in .extra?
          io << '`' << @key << "` (" << @family << ") is extra"
        in .family?
          io << '`' << @key << "` is " << @this_family << " here and " << @other_family << " there"
        end
      end
    end
  end
end
