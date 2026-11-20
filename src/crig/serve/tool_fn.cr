require "../effect/effect_family"
require "../effect/effect_kind"
require "../effect/handler_descriptor"
require "../effect/outcome"
require "../error_report"
require "../tool/extensions"
require "./dispatch"
require "./reply"
require "./serve"
require "./tool_adapter"

module Crig
  module Serve
    # The callback a runtime-defined tool runs (upstream
    # `serve::adapters::ToolCallback`): the call's arguments as the provider sent
    # them, and the context the dispatch lends. It answers with the canonical tool
    # result, which carries its own disposition.
    #
    # Upstream's alias erases a boxed future and a `Result`; here it is the call
    # itself, because Crystal has no futures and `ToolResult` already states the
    # success/failure distinction.
    alias ToolCallback = Proc(String, Crig::Tool::ToolContext, Crig::Tool::ToolResult)

    # A runtime-defined tool as a handler (upstream `serve::adapters::ToolFn`,
    # #2538): a name, a description, an argument schema and a callback, with no
    # tool type of its own. Upstream's `ToolFn` is the handler; `DynamicTool` is
    # the same tool shape a host passes to `ToolAdapter`.
    class ToolFn < Serve
      getter name : String
      getter description : String
      getter parameters : JSON::Any

      # Build a handler from a name, a description, an argument schema and the
      # callback it serves.
      def initialize(
        @name : String,
        @description : String,
        @parameters : JSON::Any,
        &@callback : ToolCallback
      )
      end

      def descriptor : Crig::Effect::HandlerDescriptor
        Crig::Effect::HandlerDescriptor.new(
          Crig::Effect.tool_key(@name),
          Crig::Effect::FamilyDescriptor.tool(@name, @description, @parameters),
        )
      end

      def serve(kind : Crig::Effect::EffectKind, dispatch : Dispatch) : Reply
        unless kind.kind.tool_call?
          return Reply.failure(Crig::Serve.wrong_family(Crig::Effect::EffectFamily::Tool, kind))
        end

        context = Crig::Serve.dispatch_context(dispatch)
        result =
          begin
            @callback.call(kind.args || "", context)
          rescue error : Exception
            Crig::Tool::ToolResult.failed(
              Crig::Tool::ToolExecutionError.other(error.message || error.class.name),
            )
          end
        Crig::Serve.publish(dispatch, context)
        Reply.outcome(Crig::Effect::Outcome.tool_result(result))
      end
    end
  end
end
