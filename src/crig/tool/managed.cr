require "./liveness"

module Crig
  module Tool
    # Opaque identity for one managed registry generation (upstream
    # `tool::ManagedToolToken`, #2538).
    #
    # A sink mints one when it installs a tool, and two tokens are equal only when
    # they are the same generation — which is how a stale refresh is refused and a
    # newer registration is protected. The token carries no drop rule: the *sink*
    # compares generations, which is what upstream's `Arc<()>` identity expresses.
    class ManagedToolToken
      def initialize
      end

      # Two tokens are one generation exactly when they are one object.
      def ==(other : self) : Bool
        same?(other)
      end

      def hash(hasher)
        object_id.hash(hasher)
      end

      # A copy of a token *is* the generation it names (upstream's `Clone` clones
      # the `Arc`), so copying must not mint another identity.
      def dup : self
        self
      end

      def clone : self
        self
      end
    end

    # A tool registry that accepts tools from an external, refreshable source
    # (upstream `tool::ManagedToolSink`, #2538).
    #
    # The contract has three rules, and they are what a runtime relies on: an
    # install is atomic and last-registration-wins, a tool whose owner reports it is
    # gone is skipped rather than installed, and a refresh changes only the names
    # whose generation it still holds — a name another registration took over is
    # left alone, and a name the source no longer offers is removed.
    #
    # `Crig::ToolServer`/`ToolServerHandle` implement it: a server holds the
    # registry, so an MCP source syncs into it through `add_managed_tools` and
    # `reconcile_managed_tools`.
    #
    # Crystal structs cannot inherit a class, so this is a marker module with the
    # two methods documented rather than abstract (upstream's
    # `impl ManagedToolSink for ToolServerHandle` is not expressible on a
    # struct handle that must stay copyable). Include it to declare the intent.
    module ManagedToolSink
      # Install the tools one source owns, answering one generation token per
      # installed name.
      #
      # ```
      # def add_managed_tools(tools : Array(Crig::DynamicTool)) : Hash(String, Crig::Tool::ManagedToolToken)
      # ```
      #
      # Reconcile one source's registrations with a refreshed list: `expected`
      # holds the generations this source still owns. Answers the new tokens.
      #
      # ```
      # def reconcile_managed_tools(
      #   expected : Hash(String, Crig::Tool::ManagedToolToken),
      #   tools : Array(Crig::DynamicTool),
      # ) : Hash(String, Crig::Tool::ManagedToolToken)
      # ```
    end
  end
end
