module Crig
  # The kind of a stream-local identity minted where a provider omitted one.
  # These values are bookkeeping only: they never become provider IDs.
  enum MintKind
    Reasoning
    EncryptedReasoning
    Block
    Output
    Tool
    Text
  end

  # Opaque key for accumulating one streamed part.  A stream key deliberately
  # has no string rendering or JSON representation; durable provider handles
  # are carried separately by WireId.
  struct StreamPartId
    enum Origin
      Wire
      Minted
    end

    @wire : String?
    @mint_kind : MintKind?
    @index : UInt64?

    private def initialize(@wire : String?, @mint_kind : MintKind?, @index : UInt64?, @origin : Origin)
    end

    def self.wire(value : String) : self
      new(value, nil, nil, Origin::Wire)
    end

    def self.minted(kind : MintKind, index : UInt64) : self
      new(nil, kind, index, Origin::Minted)
    end

    def minted? : Bool
      @origin.minted?
    end

    # Internal adapter support only: a wire-derived accumulation key may
    # supply a durable fallback when its wire family carries no separate ID.
    def wire_value? : String?
      @wire
    end

    def ==(other : self) : Bool
      @origin == other.@origin && @wire == other.@wire && @mint_kind == other.@mint_kind && @index == other.@index
    end

    def hash(hasher)
      @origin.hash(hasher)
      @wire.hash(hasher)
      @mint_kind.hash(hasher)
      @index.hash(hasher)
    end
  end

  # Durable provider-issued handle. Empty values mean absence and therefore
  # cannot be represented as an instance.
  class WireId
    getter value : String

    private def initialize(@value : String)
    end

    def self.new(value : String) : self?
      return if value.empty?
      allocate.tap(&.initialize(value))
    end

    def as_str : String
      @value
    end

    def to_s(io : IO) : Nil
      io << @value
    end
  end

  # Per-stream key minter. It creates opaque keys and never fabricates a
  # durable provider ID.
  class SyntheticIds
    @next : UInt64

    def initialize(@kind : MintKind, @next : UInt64 = 0_u64)
    end

    def self.output : self
      new(MintKind::Output)
    end

    def self.tool : self
      new(MintKind::Tool)
    end

    def self.text : self
      new(MintKind::Text)
    end

    def mint : StreamPartId
      id = StreamPartId.minted(@kind, @next)
      @next = @next &+ 1_u64
      id
    end
  end
end
