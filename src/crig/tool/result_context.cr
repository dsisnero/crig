require "json"

module Crig
  module Tool
    # Explicitly published, durable tool-result metadata (upstream
    # `tool::ToolResultContext`, #2538). Unlike `ToolContext`, this holds no
    # inbound credentials and no live runtime scopes: a tool publishes a value,
    # and this is the snapshot an effect log records.
    #
    # Its wire form is transparent — the slot document itself, with no wrapper —
    # and the keys are kept in order, because upstream's map is a `BTreeMap`
    # while Crystal's `Hash` is insertion-ordered: a reader cannot tell the
    # difference between sorted keys and sorted serialization, and a writer
    # should not make one.
    struct ToolResultContext
      # The slots, keyed by the stable key their value type declares.
      getter slots : Hash(String, JSON::Any)

      def initialize(slots : Hash(String, JSON::Any) = {} of String => JSON::Any)
        # The keys are held in order, as a `BTreeMap` holds them, so a read of
        # `#slots` and a write of the document agree.
        @slots = slots.to_a.sort_by!(&.[0]).to_h
      end

      # Read a published value, decoded as `T`. A slot that is absent reads as
      # nil, and one that does not decode raises `ToolContextError::Decode`
      # (upstream's `Result<Option<T>, ToolContextError>`.
      def get(type : T.class, key : String) : T? forall T
        slot = @slots[key]?
        slot.try { |value| T.from_json(value.to_json) }
      rescue error : Exception
        raise ToolContextError::Decode.new(key, error)
      end

      # Whether nothing was published.
      def empty? : Bool
        @slots.empty?
      end

      # The number of slots.
      def size : Int32
        @slots.size
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          @slots.keys.sort!.each do |key|
            json.field(key) { @slots[key].to_json(json) }
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull)
        object = value.as_h? || raise Crig::ProviderError.response("A tool result context must be a JSON object")
        new(object)
      end

      def ==(other : self) : Bool
        @slots == other.slots
      end
    end
  end
end
