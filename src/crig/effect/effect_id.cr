module Crig
  module Effect
    # The identity of one dispatch, minted by the dispatcher (upstream
    # `effect::EffectId`, #2538). It is the correlation key between a bus-tap
    # record, a hook observation and a host's own bookkeeping; ids are unique per
    # dispatcher and strictly increasing, so a replayer restoring a log can order
    # them again.
    struct EffectId
      include Comparable(EffectId)

      @raw : UInt64

      def initialize(@raw : UInt64)
      end

      # Build an id from its raw value (a replayer restoring a log does this).
      def self.from_raw(raw : UInt64) : self
        new(raw)
      end

      # The raw value.
      def as_u64 : UInt64
        @raw
      end

      def <=>(other : self) : Int32
        @raw <=> other.@raw
      end

      def ==(other : self) : Bool
        @raw == other.@raw
      end

      def hash(hasher)
        @raw.hash(hasher)
      end

      def to_s(io : IO) : Nil
        io << "effect:" << @raw
      end

      def inspect(io : IO) : Nil
        io << "EffectId(" << @raw << ')'
      end

      def to_json(json : JSON::Builder) : Nil
        json.number(@raw)
      end

      def self.new(pull : JSON::PullParser) : self
        new(pull.read_int.to_u64)
      end

      def self.from_json(string : String) : self
        new(JSON.parse(string).as_i64.to_u64)
      end
    end
  end
end
