require "../effect/effect_family"
require "../effect/effect_kind"
require "../effect/handler_descriptor"
require "../effect/outcome"
require "../error_kind"
require "../error_report"
require "../tool/extensions"
require "../tool/published_context"
require "./dispatch"
require "./reply"
require "./serve"

module Crig
  module Serve
    # The context a tool call runs with (upstream `serve::adapters::
    # dispatch_context`): the driver's inbound values from the dispatch's scope,
    # else an empty context, with every handle of the dispatch attached so the tool
    # reaches its runtime by type for the length of the call.
    def self.dispatch_context(dispatch : Dispatch) : Crig::Tool::ToolContext
      inbound = dispatch.scope(Crig::Tool::ToolContext)
      context = inbound ? inbound.for_dispatch : Crig::Tool::ToolContext.new
      context.with_scopes(dispatch.scopes)
    end

    # Hand what the tool published back beside the dispatch, when the driver asked
    # for it (a `PublishedContext` in the dispatch's scopes): the result carries
    # data only.
    def self.publish(dispatch : Dispatch, context : Crig::Tool::ToolContext) : Nil
      dispatch.scope(Crig::Tool::PublishedContext).try(&.publish(context))
    end

    # A tool as a handler (upstream `serve::adapters::ToolAdapter`, #2538), keyed
    # by its name. Upstream is generic over a typed `Tool`; the port's erasure is
    # `ToolDyn`, which is what a tool becomes before a bus can hold it.
    #
    # The effect's call reaches the bound tool and nothing else: a dispatch naming
    # another tool is an `internal` report, because key routing must not run a tool
    # the handler was not bound to.
    class ToolAdapter < Serve
      # The tool this handler runs.
      getter tool : Crig::ToolDyn
      # The embedding description, when the tool was wrapped retrievably.
      getter embedding : Crig::Effect::ToolEmbeddingDescriptor?

      # Wrap `tool` as a handler.
      def initialize(@tool : Crig::ToolDyn, @embedding : Crig::Effect::ToolEmbeddingDescriptor? = nil)
      end

      # Wrap a tool that also describes itself for retrieval (upstream
      # `ToolAdapter::retrievable`): its stored context and the documents it is
      # embedded by travel with the descriptor. The constraint is a compile-time
      # one, so a tool that cannot describe itself is refused when the call is
      # written, not when it runs.
      def self.retrievable(tool : T) : self forall T
        {% unless T.has_method?(:context) && T.has_method?(:embedding_docs) %}
          {% raise "ToolAdapter.retrievable needs a tool with `context` and `embedding_docs`; got #{T}" %}
        {% end %}

        new(
          tool,
          Crig::Effect::ToolEmbeddingDescriptor.new(tool.context, tool.embedding_docs),
        )
      end

      def descriptor : Crig::Effect::HandlerDescriptor
        Crig::Effect::HandlerDescriptor.new(
          Crig::Effect.tool_key(@tool.name),
          Crig::Effect::FamilyDescriptor.tool(
            @tool.name,
            @tool.description,
            @tool.parameters,
            embedding: @embedding,
          ),
        )
      end

      def serve(kind : Crig::Effect::EffectKind, dispatch : Dispatch) : Reply
        unless kind.kind.tool_call?
          return Reply.failure(Crig::Serve.wrong_family(Crig::Effect::EffectFamily::Tool, kind))
        end

        asked = kind.tool_name
        if asked && asked != @tool.name
          return Reply.failure(misrouted(asked))
        end

        Reply.outcome(Crig::Effect::Outcome.tool_result(run(@tool, kind.args || "", dispatch)))
      end

      private def misrouted(asked : String) : Crig::ErrorReport
        Crig::ErrorReport.new(
          Crig::ErrorKind::Internal,
          "tool handler `#{@tool.name}` asked to run `#{asked}`",
        )
      end

      # Run `tool` with the dispatch's context and publish what it left there.
      # A tool that raises is a failed tool rather than a failed dispatch: the
      # answer is still a tool result, which is what a consumer can read.
      private def run(tool : Crig::ToolDyn, args : String, dispatch : Dispatch) : Crig::Tool::ToolResult
        context = Crig::Serve.dispatch_context(dispatch)
        begin
          result = tool.execute(args, context)
        rescue error : Exception
          result = Crig::Tool::ToolResult.failed(
            Crig::Tool::ToolExecutionError.other(error.message || error.class.name),
          )
        end
        Crig::Serve.publish(dispatch, context)
        result
      end
    end
  end
end
