module Crig
  ALPHABET       = "_-0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
  DEFAULT_ID_LEN = 21

  def self.generate_id : String
    generate_id_with_len(DEFAULT_ID_LEN)
  end

  def self.generate_id_with_len(len : Int32) : String
    String.build(len) do |io|
      len.times do
        idx = Random::Secure.rand(ALPHABET.size)
        io << ALPHABET[idx]
      end
    end
  end

  # Error from parsing a counter id: the text was not a non-zero decimal `u64`.
  class ParseIdError < Exception
    getter text : String

    def initialize(@text : String)
      super("invalid id: expected a non-zero integer, got #{@text.inspect}")
    end
  end

  # Process-local run identifier shared by that run's hook events (upstream
  # #2419). Not secret; add a host or session scope for cross-process
  # correlation. Values increase until wraparound; raw construction and
  # deserialization do not reserve counter values.
  struct RunId
    include Comparable(RunId)

    @@counter = Atomic(UInt64).new(1_u64)

    @raw : UInt64

    private def initialize(@raw : UInt64)
    end

    # Mint the next nonzero process-local counter value.
    def self.new : RunId
      loop do
        raw = @@counter.add(1_u64)
        return new(raw) unless raw.zero?
      end
    end

    # Build an id from its raw value. `nil` for zero, which is never a valid id.
    def self.from_raw(raw : UInt64) : RunId?
      raw.zero? ? nil : new(raw)
    end

    # Parse a non-zero decimal `u64`.
    def self.parse(text : String) : RunId
      raw = text.to_u64?
      raise ParseIdError.new(text) if raw.nil? || raw.zero?

      new(raw)
    end

    # The id's raw value (never zero).
    def to_raw : UInt64
      @raw
    end

    def <=>(other : RunId) : Int32
      @raw <=> other.@raw
    end

    def ==(other : self) : Bool
      @raw == other.@raw
    end

    def hash(hasher)
      @raw.hash(hasher)
    end

    def to_s(io : IO) : Nil
      io << @raw
    end

    def inspect(io : IO) : Nil
      io << "RunId(" << @raw << ')'
    end

    def to_json(json : JSON::Builder) : Nil
      json.number(@raw)
    end

    def self.new(pull : JSON::PullParser) : RunId
      raw = pull.read_int
      raise ParseIdError.new(raw.to_s) if raw <= 0

      new(raw.to_u64)
    end

    def self.from_json(string : String) : RunId
      new(JSON::PullParser.new(string))
    end
  end

  # Caller-supplied key scoping conversation memory and provider conversation
  # state across runs (upstream #2419). Wraps the string without validation.
  struct ConversationId
    include Comparable(ConversationId)

    getter id : String

    def initialize(@id : String)
    end

    def self.from(id : String) : self
      new(id)
    end

    def as_str : String
      @id
    end

    def into_string : String
      @id
    end

    def <=>(other : ConversationId) : Int32
      @id <=> other.@id
    end

    def ==(other : self) : Bool
      @id == other.@id
    end

    def hash(hasher)
      @id.hash(hasher)
    end

    def to_s(io : IO) : Nil
      io << @id
    end

    def to_json(json : JSON::Builder) : Nil
      json.string(@id)
    end

    def self.new(pull : JSON::PullParser) : ConversationId
      new(pull.read_string)
    end

    def self.from_json(string : String) : ConversationId
      new(JSON::PullParser.new(string))
    end
  end
end
