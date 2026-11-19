require "./effect_family"
require "./handler_key"

module Crig
  module Effect
    # The first entry of a row a set of handlers does not serve (upstream
    # `effect::RowGap`, #2538): the key, the family the row needs it as, and what
    # serves the key instead, if anything.
    struct RowGap
      getter key : HandlerKey
      getter needed : EffectFamily
      getter served : EffectFamily?

      def initialize(@key : HandlerKey, @needed : EffectFamily, @served : EffectFamily? = nil)
      end

      def to_s(io : IO) : Nil
        if served = @served
          io << '`' << @key << "` is needed as " << @needed << " but served as " << served
        else
          io << '`' << @key << "` (" << @needed << ") is not served"
        end
      end
    end
  end
end
