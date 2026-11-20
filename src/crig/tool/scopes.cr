module Crig
  module Tool
    # One attached runtime handle, in the box a `Scopes` set holds (upstream's
    # `Arc<dyn Any>`): the value keeps its own type, and a reader narrows the box
    # to the type it wants.
    abstract class ScopeBox
      # The attached handle, as the wide type a reader narrows from.
      abstract def value : Object
    end

    # One handle in a box, typed exactly as it was attached.
    class ScopeOf(V) < ScopeBox
      def initialize(@value : V)
      end

      def value : Object
        @value
      end
    end

    # The runtime handles a driver lends to one dispatch (upstream's
    # `Vec<Arc<dyn Any>>` on `Dispatch` and `ToolContext`): a nested call reads one
    # by type for the length of that call, and a type nothing attached is a miss
    # rather than a guess.
    #
    # Upstream keeps trait objects and downcasts them. Crystal forbids an `Object`
    # (or `Reference`) instance variable, so each handle travels in a `ScopeOf`
    # box and the set holds the boxes; attaching a host's own type costs nothing
    # and needs no registry. A set is a reference like the boxes it holds, so
    # forwarding one to an inner dispatch shares the handles themselves.
    class Scopes
      @boxes : Array(ScopeBox)

      def initialize(@boxes : Array(ScopeBox) = [] of ScopeBox)
      end

      # A set with nothing attached.
      def self.empty : self
        new
      end

      # This set with `handle` attached.
      def with(handle : V) : self forall V
        @boxes << ScopeOf(V).new(handle)
        self
      end

      # This set with every handle of `other` attached after its own.
      def merge(other : self) : self
        @boxes.concat(other.to_a)
        self
      end

      # The first attached handle of type `T`, or nil when none was attached.
      def scope(type : T.class) : T? forall T
        @boxes.each do |box|
          value = box.value
          return value.as(T) if value.is_a?(T)
        end
        nil
      end

      # Whether anything is attached.
      def empty? : Bool
        @boxes.empty?
      end

      # How many handles are attached.
      def size : Int32
        @boxes.size
      end

      # The boxes, in the order they were attached: forwarding them shares the
      # handles themselves, as upstream's `Arc` clones do.
      def to_a : Array(ScopeBox)
        @boxes.dup
      end
    end
  end
end
