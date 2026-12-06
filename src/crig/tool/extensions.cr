require "./scopes"
require "./context_error"

module Crig
  module Tool
    # Context passed to every tool execution.
    #
    # Callers insert typed inbound values with `#insert`. Tools read those
    # values with `#get` or `#require`, and attach host-only result metadata
    # with `#insert_result`. Result hooks inspect that metadata through
    # `#result`. Neither inbound values nor result metadata are sent to the
    # model.
    #
    # Every value is data: inserting serializes it and reading decodes it, and
    # the whole context is a JSON document (`{"inbound": …, "result": …}`), so a
    # host may serialize one for an explicit scene. A read or a write that fails
    # raises `ToolContextError`, which names the slot and keeps the decoder's
    # failure as its source.
    #
    # Dispatch clones inbound values once per call. Map-level mutations
    # (inserting, replacing, or removing typed slots) affect only that
    # execution.
    class ToolContext
      @inbound : Hash(String, String)?
      @result : Hash(String, String)?
      # The driver's runtime handles for this call (upstream `scopes`): never
      # serialized, never part of the published result, and dropped when the call
      # is over.
      @scopes : Scopes?

      def initialize
      end

      # Internal: construct with pre-populated inbound map.
      def initialize_with_inbound(@inbound : Hash(String, String)?)
      end

      # -- Inbound --

      # Insert an inbound typed value, returning the displaced value if it decodes
      # as `T`. A differently shaped displaced value is replaced successfully and
      # answers nil, and an unencodable value leaves the slot unchanged
      # (upstream `ToolContext::insert`).
      def insert(val : T) : T? forall T
        key = {{ T.name.stringify }}
        encoded = encode(key, val)
        map = @inbound ||= {} of String => String
        prev_json = map[key]?
        map[key] = encoded
        prev_json.try { |j| decode?(key, T, j) }
      end

      # Read an inbound typed value: nil when absent, a decode failure when the
      # slot holds something that is not a `T`.
      def get(type : T.class) : T? forall T
        map = @inbound
        return unless map
        json = map[{{ T.name.stringify }}]?
        json.try { |j| decode({{ T.name.stringify }}, T, j) }
      end

      # Require an inbound typed value, raising `ToolContextError::Missing` when
      # the slot is absent.
      def require(type : T.class) : T forall T
        val = get(T)
        val || raise ToolContextError::Missing.new({{ T.name.stringify }})
      end

      # Mutably access an inbound typed value.
      def get_mut(type : T.class) : T? forall T
        get(T)
      end

      # Remove an inbound typed value. The slot is gone even if decoding its
      # former value fails (upstream `ToolContext::remove`).
      def remove(type : T.class) : T? forall T
        map = @inbound
        return unless map
        key = {{ T.name.stringify }}
        json = map.delete(key)
        @inbound = nil if map.empty?
        json.try { |j| decode(key, T, j) }
      end

      # Whether this context contains the inbound type T.
      def contains?(type : T.class) : Bool forall T
        !!(@inbound.try(&.has_key?({{ T.name.stringify }})))
      end

      # The inbound values this context holds (upstream `ToolContext::len`,
      # which counts the inbound map only).
      def size : Int32
        @inbound.try(&.size) || 0
      end

      # Whether the context holds nothing at all: no inbound values and no
      # result metadata (upstream `ToolContext::is_empty`, which checks both).
      def empty? : Bool
        results = @result
        size == 0 && (results.nil? || results.empty?)
      end

      # -- Result metadata --

      # Attach host-only metadata to this execution's result.
      def insert_result(val : T) : T? forall T
        key = {{ T.name.stringify }}
        encoded = encode(key, val)
        map = @result ||= {} of String => String
        prev_json = map[key]?
        map[key] = encoded
        prev_json.try { |j| decode?(key, T, j) }
      end

      # Read host-only result metadata.
      def result(type : T.class) : T? forall T
        map = @result
        return unless map
        json = map[{{ T.name.stringify }}]?
        json.try { |j| decode({{ T.name.stringify }}, T, j) }
      end

      # Require host-only result metadata.
      def require_result(type : T.class) : T forall T
        val = result(T)
        val || raise ToolContextError::Missing.new({{ T.name.stringify }})
      end

      # -- Runtime scopes --

      # Attach one of the driver's handles for this call
      # (upstream `ToolContext::with_scope`).
      def with_scope(handle : V) : self forall V
        scopes = @scopes ||= Scopes.empty
        scopes.with(handle)
        self
      end

      # Attach the driver's handles for this call, as the dispatch carries them
      # (upstream `ToolContext::with_scopes`).
      def with_scopes(scopes : Scopes) : self
        attached = @scopes ||= Scopes.empty
        attached.merge(scopes)
        self
      end

      # The first attached handle of type `T`, or nil when the driver attached
      # none (upstream `ToolContext::scope`).
      def scope(type : T.class) : T? forall T
        @scopes.try(&.scope(T))
      end

      # Drop the handles: the call is over and the context is data again
      # (upstream `ToolContext::clear_scope`).
      def clear_scope : Nil
        @scopes = nil
      end

      # -- Dispatch semantics --

      # Build a fresh execution context with the same inbound values and the same
      # runtime handles, and no result metadata.
      def for_dispatch : ToolContext
        cloned = inbound_only
        if scopes = @scopes
          cloned.with_scopes(scopes)
        end
        cloned
      end

      # A context carrying only the inbound values, with no result metadata.
      # Used to hand the caller's inbound context to a sub-agent invoked as a
      # tool (upstream `ToolContext::inbound_only`).
      def inbound_only : ToolContext
        cloned = ToolContext.allocate
        if inbound = @inbound
          cloned.initialize_with_inbound(inbound.dup)
        else
          cloned.initialize_with_inbound(nil)
        end
        cloned
      end

      # Publish metadata produced by one dispatch while preserving the caller's
      # inbound values.
      def accept_dispatch_result(dispatched : ToolContext)
        @result = dispatched.@result
      end

      # Clear metadata from the previous dispatch before starting another one.
      def clear_dispatch_result
        @result = nil
      end

      # Restore durable output while keeping this dispatch's inbound values
      # (upstream `ToolContext::with_result_context`).
      def with_result_context(context : ToolResultContext) : self
        @result = context.slots.transform_values(&.to_json)
        self
      end

      # The snapshot an effect log records (upstream `ToolContext::result_context`):
      # the published result metadata and nothing else — never the inbound values,
      # which are the caller's and may carry credentials.
      def result_context : ToolResultContext
        map = @result
        return ToolResultContext.new unless map

        ToolResultContext.new(map.transform_values { |value| JSON.parse(value) })
      end

      # Two contexts are equal when their *data* is (upstream's derived
      # `PartialEq`): the inbound values and the result metadata. The runtime
      # handles are not data — a scope never makes two contexts differ.
      def ==(other : self) : Bool
        @inbound == other.@inbound && @result == other.@result
      end

      def hash(hasher)
        @inbound.hash(hasher)
        @result.hash(hasher)
      end

      # The slot types this context holds, never their values (upstream's
      # `Debug` for `ToolContext`): a context is logged freely, so what it
      # carries must not reach the log.
      def inspect(io : IO) : Nil
        io << "#<" << self.class << ":0x" << object_id.to_s(16)
        io << " inbound_types=" << slot_types(@inbound)
        io << " result_types=" << slot_types(@result)
        io << ">"
      end

      # The context as a document (upstream's derived `Serialize`): the two slot
      # maps, each omitted when empty, and never the runtime handles. Every
      # value is data, so an explicit scene serialization contains the inbound
      # values and is the host's to protect.
      def to_json(json : JSON::Builder) : Nil
        JSON::Any.new(document).to_json(json)
      end

      # A context read back from its document. Missing maps read as empty, so an
      # empty context is `{}`.
      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull)
        object = value.as_h? || raise Crig::ProviderError.response("A tool context must be a JSON object")
        context = ToolContext.new
        context.initialize_from_maps(serialized(object["inbound"]?), serialized(object["result"]?))
        context
      end

      # Internal: construct with both slot maps pre-populated, as a document read
      # hands them over.
      def initialize_from_maps(@inbound : Hash(String, String)?, @result : Hash(String, String)?)
      end

      # Internal: decode a whole document into a context.
      private def self.serialized(value : JSON::Any?) : Hash(String, String)?
        object = value.try(&.as_h?)
        return unless object

        object.transform_values(&.to_json)
      end

      private def document : Hash(String, JSON::Any)
        doc = {} of String => JSON::Any
        if inbound = @inbound
          doc["inbound"] = JSON::Any.new(inbound.transform_values { |text| JSON.parse(text) }) unless inbound.empty?
        end
        if results = @result
          doc["result"] = JSON::Any.new(results.transform_values { |text| JSON.parse(text) }) unless results.empty?
        end
        doc
      end

      # A value's JSON form, or the encode failure that kept it out of the slot.
      private def encode(key : String, value) : String
        value.to_json
      rescue error : Exception
        raise ToolContextError::Encode.new(key, error)
      end

      private def decode(key : String, type : T.class, json : String) : T forall T
        T.from_json(json)
      rescue error : Exception
        raise ToolContextError::Decode.new(key, error)
      end

      # A displaced slot's decode: a value that is not a `T` is replaced
      # successfully and answers nil (upstream's `.ok()`), unlike a read.
      private def decode?(key : String, type : T.class, json : String) : T? forall T
        decode(key, T, json)
      rescue ToolContextError::Decode
        nil
      end

      private def slot_types(map : Hash(String, String)?) : String
        map.try(&.keys.sort!.join(',')) || ""
      end
    end
  end
end
