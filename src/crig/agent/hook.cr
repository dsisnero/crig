require "json"

module Crig
  class Scratchpad
    @inner : Tool::ToolContext = Tool::ToolContext.new
    @mutex : Mutex = Mutex.new(:reentrant)

    def initialize(@shared : Scratchpad? = nil)
      if shared
        @inner = shared.@inner
        @mutex = shared.@mutex
      end
    end

    def insert(val : T) : T? forall T
      @mutex.synchronize { @inner.insert(val) }
    end

    def get(type : T.class) : T? forall T
      @mutex.synchronize { @inner.get(T) }
    end

    def contains?(type : T.class) : Bool forall T
      @mutex.synchronize { @inner.contains?(T) }
    end

    def remove(type : T.class) : T? forall T
      @mutex.synchronize { @inner.remove(T) }
    end

    def update(type : T.class, initial : T? = nil, & : T -> _) : T forall T
      @mutex.synchronize do
        val = @inner.get(T)
        unless val
          val = initial || begin
            T.from_json("{}")
          rescue JSON::SerializableError
            raise "Scratchpad#update: no stored value for #{T} and from_json({}) failed. Provide an initial value via .insert or pass initial: to update."
          end
        end
        yield val
        @inner.insert(val)
        val
      end
    end
  end

  struct HookContext
    getter run_id : RunId
    property turn : Int32 = 0
    getter? is_streaming : Bool
    getter agent_name : String?
    getter scratchpad : Scratchpad

    def initialize(@is_streaming : Bool, @agent_name : String? = nil, scratchpad : Scratchpad? = nil)
      @run_id = RunId.new
      @turn = 0
      @scratchpad = scratchpad || Scratchpad.new
    end

    def turn=(value : Int32) : Nil
      @turn = value
    end
  end

  struct RequestPatch
    property preamble : String?
    property temperature : Float64?
    property max_tokens : UInt64?
    property tool_choice : Completion::ToolChoice?
    property active_tools : Array(String)?
    property additional_params : JSON::Any?
    property extra_context : Array(Completion::Document)
    property history : Array(Completion::Message)?

    def initialize(
      @preamble : String? = nil,
      @temperature : Float64? = nil,
      @max_tokens : UInt64? = nil,
      @tool_choice : Completion::ToolChoice? = nil,
      @active_tools : Array(String)? = nil,
      @additional_params : JSON::Any? = nil,
      @extra_context : Array(Completion::Document) = [] of Completion::Document,
      @history : Array(Completion::Message)? = nil,
    )
    end

    def preamble(value : String) : self
      @preamble = value
      self
    end

    def temperature(value : Float64) : self
      @temperature = value
      self
    end

    def max_tokens(value : UInt64) : self
      @max_tokens = value
      self
    end

    def tool_choice(value : Completion::ToolChoice) : self
      @tool_choice = value
      self
    end

    def active_tools(names : Array(String)) : self
      @active_tools = names
      self
    end

    def additional_params(value : Hash(String, JSON::Any)) : self
      @additional_params = JSON::Any.new(value)
      self
    end

    def extra_context(docs : Array(Completion::Document)) : self
      @extra_context.concat(docs)
      self
    end

    def context(doc : Completion::Document) : self
      @extra_context << doc
      self
    end

    def history(messages : Array(Completion::Message)) : self
      @history = messages
      self
    end

    def empty? : Bool
      @preamble.nil? && @temperature.nil? && @max_tokens.nil? &&
        @tool_choice.nil? && @active_tools.nil? && @additional_params.nil? &&
        @extra_context.empty? && @history.nil?
    end

    def merge(later : RequestPatch) : RequestPatch
      ec = @extra_context + later.@extra_context
      ap = merge_params(@additional_params, later.@additional_params)
      pmb = merge_last_wins(@preamble, later.@preamble)
      tmp = merge_last_wins(@temperature, later.@temperature)
      mt = merge_last_wins(@max_tokens, later.@max_tokens)
      tc = merge_last_wins(@tool_choice, later.@tool_choice)
      hist = merge_last_wins(@history, later.@history)
      at = merge_active_tools(@active_tools, later.@active_tools)

      RequestPatch.new(
        preamble: pmb,
        temperature: tmp,
        max_tokens: mt,
        tool_choice: tc,
        active_tools: at,
        additional_params: ap,
        extra_context: ec,
        history: hist,
      )
    end

    private def merge_last_wins(earlier, later)
      later || earlier
    end

    private def merge_active_tools(earlier : Array(String)?, later : Array(String)?)
      case {earlier, later}
      when {Array(String), Array(String)}
        e = earlier.as(Array(String))
        l_set = later.as(Array(String)).to_set
        e.select { |name| l_set.includes?(name) }
      else
        earlier || later
      end
    end

    private def merge_params(earlier : JSON::Any?, later : JSON::Any?)
      case {earlier, later}
      when {JSON::Any, JSON::Any}
        e = earlier.as(JSON::Any)
        l = later.as(JSON::Any)
        if e.as_h? && l.as_h?
          merged = e.as_h.dup
          l.as_h.each { |k, v| merged[k] = v }
          JSON::Any.new(merged)
        else
          l
        end
      else
        later || earlier
      end
    end
  end

  # -- Event-specific action types (upstream v0.41.0) --

  struct CompletionCallAction
    enum Kind
      Cont; PatchRequest; Stop
    end

    getter kind : Kind
    getter patch : RequestPatch?
    getter reason : String?

    def initialize(@kind : Kind, @patch : RequestPatch? = nil, @reason : String? = nil)
    end

    def self.cont : self
      new(Kind::Cont)
    end

    def self.patch_request(patch : RequestPatch) : self
      new(Kind::PatchRequest, patch: patch)
    end

    def self.stop(reason : String) : self
      new(Kind::Stop, reason: reason)
    end
  end

  struct ToolCallAction
    enum Kind
      Cont; Rewrite; Stop
    end

    getter kind : Kind
    getter args : JSON::Any?
    getter reason : String?

    def initialize(@kind : Kind, @args : JSON::Any? = nil, @reason : String? = nil)
    end

    def self.cont : self
      new(Kind::Cont)
    end

    def self.rewrite(args : JSON::Any) : self
      new(Kind::Rewrite, args: args)
    end

    def self.stop(reason : String) : self
      new(Kind::Stop, reason: reason)
    end
  end

  struct ToolResultAction
    enum Kind
      Cont; Rewrite; Stop
    end

    getter kind : Kind
    getter output : Tool::ToolOutput?
    getter reason : String?

    def initialize(@kind : Kind, @output : Tool::ToolOutput? = nil, @reason : String? = nil)
    end

    def self.cont : self
      new(Kind::Cont)
    end

    def self.rewrite(output : Tool::ToolOutput) : self
      new(Kind::Rewrite, output: output)
    end

    def self.stop(reason : String) : self
      new(Kind::Stop, reason: reason)
    end
  end

  struct InvalidToolCallAction
    enum Kind
      Fail; Retry; Repair; Skip; Stop
    end

    getter kind : Kind
    getter feedback : String?
    getter tool_name : String?
    getter reason : String?

    def initialize(@kind : Kind, @feedback : String? = nil, @tool_name : String? = nil, @reason : String? = nil)
    end

    def self.fail : self
      new(Kind::Fail)
    end

    def self.retry(feedback : String) : self
      new(Kind::Retry, feedback: feedback)
    end

    def self.repair(tool_name : String) : self
      new(Kind::Repair, tool_name: tool_name)
    end

    def self.skip(reason : String) : self
      new(Kind::Skip, reason: reason)
    end

    # Cancel the run with `reason` instead of recovering or failing the call
    # (upstream `InvalidToolCallAction::stop`).
    def self.stop(reason : String) : self
      new(Kind::Stop, reason: reason)
    end
  end

  struct ObservationAction
    enum Kind
      Cont; Stop
    end

    getter kind : Kind
    getter reason : String?

    def initialize(@kind : Kind, @reason : String? = nil)
    end

    def self.cont : self
      new(Kind::Cont)
    end

    def self.stop(reason : String) : self
      new(Kind::Stop, reason: reason)
    end
  end

  struct ModelTurnAction
    enum Kind
      Cont; Retry; Stop
    end

    getter kind : Kind
    getter feedback : String?
    getter reason : String?

    def initialize(@kind : Kind, @feedback : String? = nil, @reason : String? = nil)
    end

    def self.cont : self
      new(Kind::Cont)
    end

    # Re-run the same prompt and preceding history, discarding the rejected
    # assistant turn. This is the portable v0.42 retry-on-truncation action.
    def self.repeat : self
      new(Kind::Retry)
    end

    # Preserve the rejected assistant turn and add corrective user feedback
    # before preparing another attempt.
    def self.retry(feedback : String) : self
      new(Kind::Retry, feedback: feedback)
    end

    def self.stop(reason : String) : self
      new(Kind::Stop, reason: reason)
    end
  end

  # Candidate models visible to one pending model-call boundary. This is only
  # produced for runtime-erased `ModelHandle` runners, where a hook can replace
  # the candidate without changing the runner's Crystal type.
  struct ModelSelection
    getter prompt : Completion::Message
    getter history : Array(Completion::Message)
    getter request_patch : RequestPatch?
    getter previous_model : ModelHandle?
    getter default_model : ModelHandle
    getter selected_model : ModelHandle

    def initialize(
      @prompt : Completion::Message,
      @history : Array(Completion::Message),
      @request_patch : RequestPatch?,
      @previous_model : ModelHandle?,
      @default_model : ModelHandle,
      @selected_model : ModelHandle,
    )
    end
  end

  struct ModelSelectionAction
    enum Kind
      Cont; Select; Stop
    end

    getter kind : Kind
    getter model : ModelHandle?
    getter reason : String?

    def initialize(@kind : Kind, @model : ModelHandle? = nil, @reason : String? = nil)
    end

    def self.cont : self
      new(Kind::Cont)
    end

    def self.select(model : ModelHandle) : self
      new(Kind::Select, model: model)
    end

    def self.stop(reason : String) : self
      new(Kind::Stop, reason: reason)
    end
  end

  # Provider-neutral record delivered when one model attempt has been
  # normalized but before it is accepted into run history. It deliberately
  # carries only canonical content and metadata so hooks remain independent of
  # concrete model response types.
  struct ModelTurnFinished
    getter turn : Int32
    getter content : Array(Completion::AssistantContent)
    getter usage : Completion::Usage
    getter response_metadata : Completion::ResponseMetadata?
    getter finish_reason : Completion::FinishReason?
    getter max_tokens : UInt64?

    def initialize(
      @turn : Int32,
      @content : Array(Completion::AssistantContent),
      @usage : Completion::Usage,
      @response_metadata : Completion::ResponseMetadata? = nil,
      @max_tokens : UInt64? = nil,
    )
      @finish_reason = @response_metadata.try(&.finish_reason)
    end

    def identity : Completion::ResponseIdentity
      @response_metadata.try(&.identity) || Completion::ResponseIdentity.new
    end

    def raw : JSON::Any
      @response_metadata.try(&.raw) || JSON::Any.new(nil)
    end
  end

  # One streaming reasoning fragment. `id` is the run-local correlator; the
  # optional provider id is durable metadata and never substitutes for it.
  # Streaming reasoning delta (upstream `ReasoningDelta`): the reasoning part,
  # the fragment just received, and the text accumulated for that part.
  struct ReasoningDelta
    # The reasoning part: stable across its deltas and its end.
    getter part : Streaming::Part
    # Newly received reasoning fragment.
    getter delta : String
    # Reasoning text accumulated for this reasoning part through this delta.
    getter aggregated : String

    def initialize(@part : Streaming::Part, @delta : String, @aggregated : String)
    end
  end

  # -- Legacy Flow struct (deprecated) --

  struct Flow
    enum Kind
      Continue
      Terminate
      Skip
      RewriteArgs
      RewriteResult
      PatchRequest
      Fail
      Retry
      Repair
    end

    getter kind : Kind
    getter reason : String?
    getter feedback : String?
    getter tool_name : String?
    getter args : JSON::Any?
    getter result : String?
    getter patch : RequestPatch?

    private def initialize(@kind : Kind, @reason : String? = nil, @feedback : String? = nil,
                           @tool_name : String? = nil, @args : JSON::Any? = nil,
                           @result : String? = nil, @patch : RequestPatch? = nil)
    end

    def self.cont : self
      new(Kind::Continue)
    end

    def self.terminate(reason : String) : self
      new(Kind::Terminate, reason: reason)
    end

    def self.skip(reason : String) : self
      new(Kind::Skip, reason: reason)
    end

    def self.rewrite_args(args : JSON::Any) : self
      new(Kind::RewriteArgs, args: args)
    end

    def self.rewrite_result(result : String) : self
      new(Kind::RewriteResult, result: result)
    end

    def self.patch_request(patch : RequestPatch) : self
      new(Kind::PatchRequest, patch: patch)
    end

    def self.fail : self
      new(Kind::Fail)
    end

    def self.retry(feedback : String) : self
      new(Kind::Retry, feedback: feedback)
    end

    def self.repair(tool_name : String) : self
      new(Kind::Repair, tool_name: tool_name)
    end

    # Allow comparison of equality for simple flows
    def ==(other : Flow) : Bool
      @kind == other.@kind
    end
  end

  enum StepEventKind
    CompletionCall
    CompletionResponse
    ModelTurnFinished
    InvalidToolCall
    ToolCall
    ToolResult
    TextDelta
    ToolCallDelta
    StreamResponseFinish
  end

  module AgentHook
    # Legacy: single event dispatch (deprecated — override event-specific methods instead).
    abstract def on_event(ctx : HookContext, event : StepEvent) : Flow

    # Selects a runtime-erased model after completion-call hooks have merged
    # their patch and before request preparation starts.
    def on_model_select(ctx : HookContext, event : ModelSelection) : ModelSelectionAction
      ModelSelectionAction.cont
    end

    # Event-specific hooks (upstream v0.41.0+).
    # Default implementations delegate to on_event for backward compatibility.
    def on_completion_call(ctx : HookContext, event : StepEvent) : CompletionCallAction
      flow = on_event(ctx, event)
      if flow.kind.continue?
        CompletionCallAction.cont
      elsif flow.kind.patch_request?
        CompletionCallAction.patch_request(flow.patch || RequestPatch.new)
      elsif flow.kind.terminate?
        CompletionCallAction.stop(flow.reason || "terminated")
      else
        CompletionCallAction.cont
      end
    end

    def on_tool_call(ctx : HookContext, event : StepEvent) : ToolCallAction
      flow = on_event(ctx, event)
      if flow.kind.continue?
        ToolCallAction.cont
      elsif flow.kind.rewrite_args?
        ToolCallAction.rewrite(flow.args || JSON.parse(%({})))
      elsif flow.kind.skip? || flow.kind.terminate?
        ToolCallAction.stop(flow.reason || "skipped")
      else
        ToolCallAction.cont
      end
    end

    def on_tool_result(ctx : HookContext, event : StepEvent) : ToolResultAction
      flow = on_event(ctx, event)
      if flow.kind.continue?
        ToolResultAction.cont
      elsif flow.kind.rewrite_result?
        ToolResultAction.rewrite(Tool::ToolOutput.text(flow.result || ""))
      elsif flow.kind.skip? || flow.kind.terminate?
        ToolResultAction.stop(flow.reason || "skipped")
      else
        ToolResultAction.cont
      end
    end

    # The decision a hook makes about a call the turn does not allow, or nil
    # when it has no opinion (upstream returns
    # `Option<InvalidToolCallAction>`): the next hook decides, and the runner's
    # unhandled-call policy applies only when every hook declines.
    def on_invalid_tool_call(ctx : HookContext, event : StepEvent) : InvalidToolCallAction?
      flow = on_event(ctx, event)
      if flow.kind.fail?
        InvalidToolCallAction.fail
      elsif flow.kind.retry?
        InvalidToolCallAction.retry(flow.feedback || "try again")
      elsif flow.kind.repair?
        InvalidToolCallAction.repair(flow.tool_name || event.tool_name || "")
      elsif flow.kind.skip?
        InvalidToolCallAction.skip(flow.reason || "skipped")
      elsif flow.kind.terminate?
        InvalidToolCallAction.stop(flow.reason || "terminated")
      end
    end

    def on_observation(ctx : HookContext, event : StepEvent) : ObservationAction
      flow = on_event(ctx, event)
      if flow.kind.continue?
        ObservationAction.cont
      elsif flow.kind.terminate?
        ObservationAction.stop(flow.reason || "terminated")
      else
        ObservationAction.cont
      end
    end

    # Observes one normalized non-streaming provider response. This remains
    # separate from generic observation so hooks can rely on the raw metadata
    # carrier without inspecting an event-kind switch.
    def on_completion_response(ctx : HookContext, event : StepEvent) : ObservationAction
      on_observation(ctx, event)
    end

    # Streaming text-delta observation (upstream v0.41.0+). Defaults to
    # dispatching through the legacy observation path for backward compatibility.
    def on_text_delta(ctx : HookContext, event : StepEvent) : ObservationAction
      on_observation(ctx, event)
    end

    def on_tool_call_delta(ctx : HookContext, event : StepEvent) : ObservationAction
      on_observation(ctx, event)
    end

    def on_reasoning_delta(ctx : HookContext, event : ReasoningDelta) : ObservationAction
      on_observation(ctx, StepEvent.reasoning_delta(event))
    end

    def on_stream_response_finish(ctx : HookContext, event : StepEvent) : ObservationAction
      on_observation(ctx, event)
    end

    # A completed model attempt may be accepted, retried, or stopped before
    # tool execution/finalization. Legacy hooks retain their existing flow
    # behavior, including retry feedback.
    def on_model_turn_finished(ctx : HookContext, event : ModelTurnFinished) : ModelTurnAction
      flow = on_event(ctx, StepEvent.model_turn_finished(event))
      if flow.kind.retry?
        ModelTurnAction.retry(flow.feedback || "try again")
      elsif flow.kind.terminate?
        ModelTurnAction.stop(flow.reason || "terminated")
      else
        ModelTurnAction.cont
      end
    end
  end

  struct StepEvent
    enum Kind
      CompletionCall
      CompletionResponse
      ModelTurnFinished
      InvalidToolCall
      ToolCall
      ToolResult
      TextDelta
      ReasoningDelta
      ToolCallDelta
      StreamResponseFinish
    end

    getter kind : Kind
    getter prompt_text : String?
    getter tool_name : String?
    getter tool_call_id : String?
    getter internal_call_id : String?
    getter args : String?
    getter result : String?
    getter delta : String?
    getter aggregated : String?
    getter turn : Int32?
    # The part a streaming fragment belongs to, on a reasoning or tool-call
    # delta (upstream's `ReasoningDelta`/`ToolCallDelta` `part`).
    getter part : Crig::Streaming::Part?
    getter raw_response : String?
    getter choice_text : String?
    getter response_metadata : Crig::Completion::ResponseMetadata?
    # Why the call was rejected, on an invalid-call event
    # (upstream `InvalidToolCallContext::reason`).
    getter reason : Crig::InvalidToolCallReason?

    private def initialize(
      @kind : Kind,
      @prompt_text : String? = nil,
      @tool_name : String? = nil,
      @tool_call_id : String? = nil,
      @internal_call_id : String? = nil,
      @args : String? = nil,
      @result : String? = nil,
      @delta : String? = nil,
      @aggregated : String? = nil,
      @turn : Int32? = nil,
      @raw_response : String? = nil,
      @choice_text : String? = nil,
      @response_metadata : Crig::Completion::ResponseMetadata? = nil,
      @reason : Crig::InvalidToolCallReason? = nil,
      @part : Crig::Streaming::Part? = nil,
    )
    end

    def self.completion_call(prompt_text : String, turn : Int32) : self
      new(Kind::CompletionCall, prompt_text: prompt_text, turn: turn)
    end

    def self.completion_response(prompt_text : String, raw_response : String, choice_text : String = "") : self
      new(Kind::CompletionResponse, prompt_text: prompt_text, raw_response: raw_response, choice_text: choice_text)
    end

    def self.completion_response(prompt_text : String, metadata : Crig::Completion::ResponseMetadata, choice_text : String = "") : self
      new(
        Kind::CompletionResponse,
        prompt_text: prompt_text,
        raw_response: metadata.raw.to_json,
        choice_text: choice_text,
        response_metadata: metadata,
      )
    end

    def self.stream_response_finish(metadata : Crig::Completion::ResponseMetadata) : self
      new(
        Kind::StreamResponseFinish,
        raw_response: metadata.raw.to_json,
        response_metadata: metadata,
      )
    end

    def self.model_turn_finished(event : ModelTurnFinished) : self
      new(
        Kind::ModelTurnFinished,
        turn: event.turn,
        choice_text: event.content.compact_map(&.text).map(&.text).join,
        response_metadata: event.response_metadata,
      )
    end

    def self.tool_call(tool_name : String | Completion::ToolName, tool_call_id : String?, internal_call_id : String, args : String) : self
      new(Kind::ToolCall, tool_name: tool_name.to_s, tool_call_id: tool_call_id, internal_call_id: internal_call_id, args: args)
    end

    # An invalid call, with the reason it was rejected (upstream's
    # `on_invalid_tool_call(ctx, context)` event).
    def self.invalid_tool_call(context : Crig::InvalidToolCallContext) : self
      new(
        Kind::InvalidToolCall,
        tool_name: context.tool_name,
        tool_call_id: context.tool_call_id,
        internal_call_id: context.internal_call_id,
        args: context.args,
        reason: context.reason,
      )
    end

    def self.tool_result(tool_name : String, tool_call_id : String?, internal_call_id : String, args : String, result : String) : self
      new(Kind::ToolResult, tool_name: tool_name, tool_call_id: tool_call_id, internal_call_id: internal_call_id, args: args, result: result)
    end

    def self.text_delta(delta : String, aggregated : String = "") : self
      new(Kind::TextDelta, delta: delta, aggregated: aggregated)
    end

    def self.reasoning_delta(event : ReasoningDelta) : self
      new(
        Kind::ReasoningDelta,
        internal_call_id: event.part.index.to_s,
        part: event.part,
        delta: event.delta,
        aggregated: event.aggregated,
      )
    end

    def self.tool_call_delta(tool_call_id : String?, internal_call_id : String, tool_name : String?, delta : String, aggregated : String = "", part : Crig::Streaming::Part? = nil) : self
      new(Kind::ToolCallDelta, tool_call_id: tool_call_id, internal_call_id: internal_call_id, tool_name: tool_name, delta: delta, aggregated: aggregated, part: part)
    end

    def completion_call? : Bool
      @kind.completion_call?
    end

    def tool_call? : Bool
      @kind.tool_call?
    end

    def tool_result? : Bool
      @kind.tool_result?
    end

    def text_delta? : Bool
      @kind.text_delta?
    end

    def tool_call_delta? : Bool
      @kind.tool_call_delta?
    end

    def stream_response_finish? : Bool
      @kind.stream_response_finish?
    end
  end
end
