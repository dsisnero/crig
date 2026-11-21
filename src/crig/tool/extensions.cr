require "./scopes"

module Crig
  module Tool
    # A required typed value was missing from a ToolContext.
    class MissingToolContext < Exception
      getter type_name : String

      def initialize(@type_name : String)
        super("required tool context value of type `#{@type_name}` was not found")
      end
    end

    # Context passed to every tool execution.
    #
    # Callers insert typed inbound values with `#insert`. Tools read those
    # values with `#get` or `#require`, and attach host-only result metadata
    # with `#insert_result`. Result hooks inspect that metadata through
    # `#result`. Neither inbound values nor result metadata are sent to the
    # model.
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

      # Insert an inbound typed value, returning the displaced value if present.
      def insert(val : T) : T? forall T
        key = {{ T.name.stringify }}
        map = @inbound ||= {} of String => String
        prev_json = map[key]?
        map[key] = val.to_json
        prev_json.try { |j| T.from_json(j) }
      end

      # Read an inbound typed value.
      def get(type : T.class) : T? forall T
        map = @inbound
        return unless map
        json = map[{{ T.name.stringify }}]?
        json.try { |j| T.from_json(j) }
      end

      # Require an inbound typed value, raising MissingToolContext if absent.
      def require(type : T.class) : T forall T
        val = get(T)
        val || raise MissingToolContext.new({{ T.name.stringify }})
      end

      # Mutably access an inbound typed value.
      def get_mut(type : T.class) : T? forall T
        get(T)
      end

      # Remove an inbound typed value.
      def remove(type : T.class) : T? forall T
        map = @inbound
        return unless map
        key = {{ T.name.stringify }}
        json = map.delete(key)
        @inbound = nil if map.empty?
        json.try { |j| T.from_json(j) }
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
        map = @result ||= {} of String => String
        prev_json = map[key]?
        map[key] = val.to_json
        prev_json.try { |j| T.from_json(j) }
      end

      # Read host-only result metadata.
      def result(type : T.class) : T? forall T
        map = @result
        return unless map
        json = map[{{ T.name.stringify }}]?
        json.try { |j| T.from_json(j) }
      end

      # Require host-only result metadata.
      def require_result(type : T.class) : T forall T
        val = result(T)
        val || raise MissingToolContext.new({{ T.name.stringify }})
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

      private def slot_types(map : Hash(String, String)?) : String
        map.try(&.keys.sort!.join(',')) || ""
      end
    end

    # Legacy alias for backward compatibility.
    MissingExtension = MissingToolContext

    # Legacy aliases — deprecated, use ToolContext instead.
    class ToolCallExtensions < ToolContext
    end

    class ToolResultExtensions
      @inner : Hash(String, String)?

      def initialize
      end

      def insert(val : T) : T? forall T
        key = {{ T.name.stringify }}
        map = @inner ||= {} of String => String
        prev_json = map[key]?
        map[key] = val.to_json
        prev_json.try { |j| T.from_json(j) }
      end

      def get(type : T.class) : T? forall T
        map = @inner
        return unless map
        json = map[{{ T.name.stringify }}]?
        json.try { |j| T.from_json(j) }
      end

      def require(type : T.class) : T forall T
        val = get(T)
        val || raise MissingToolContext.new({{ T.name.stringify }})
      end

      def get_mut(type : T.class) : T? forall T
        get(T)
      end

      def remove(type : T.class) : T? forall T
        map = @inner
        return unless map
        json = map.delete({{ T.name.stringify }})
        json.try { |j| T.from_json(j) }
      end

      def contains?(type : T.class) : Bool forall T
        !!(@inner.try(&.has_key?({{ T.name.stringify }})))
      end

      def size : Int32
        @inner.try(&.size) || 0
      end

      def empty? : Bool
        size == 0
      end
    end
  end
end
