require "./extensions"

module Crig
  module Tool
    # What a tool published into its dispatch context, handed back *beside* the
    # dispatch rather than on the wire (upstream `tool::PublishedContext`, #2538):
    # a driver attaches an empty one to the dispatch's scopes, the adapter fills it
    # once the tool ran, and the driver reads it after the answer.
    #
    # One per dispatch: a second publish replaces the first. Publication is data —
    # the handles are dropped as it happens, so a recorder never holds a runtime
    # scope — and it must finish before the answer is resolved.
    class PublishedContext
      @context : ToolContext?

      def initialize
        @context = nil
      end

      # The recorder's non-consuming snapshot: the published result metadata, if
      # anything was published.
      def result_context : ToolResultContext?
        @context.try(&.result_context)
      end

      # The adapter's write: the context after the tool ran, with its runtime
      # handles dropped.
      def publish(context : ToolContext) : Nil
        context.clear_scope
        @context = context
      end

      # The driver's read: what was published, leaving nothing.
      def take : ToolContext?
        context = @context
        @context = nil
        context
      end
    end
  end
end
