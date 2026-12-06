require "wait_group"

module Crig
  class AgentRunner(M)
    @model : M
    @max_turns : Int32 = 1
    @max_invalid_tool_call_retries : Int32 = 0
    @max_consecutive_malformed_tool_calls : Int32? = nil
    @provider_retries : Int32 = 3
    @agent_name : String? = nil
    @preamble : String? = nil
    @static_context : Array(Completion::Request::Document) = [] of Completion::Request::Document
    @temperature : Float64? = nil
    @max_tokens : UInt64? = nil
    @additional_params : JSON::Any?
    @tool_choice : Completion::ToolChoice?
    @output_tool_name : String? = nil
    @output_tool_description : String = Crig::StructuredOutput::OUTPUT_TOOL_DESCRIPTION
    @augment_output_preamble : Bool = true
    @ignore_unhandled_invalid_tool_calls : Bool = false
    @output_mode : OutputMode = OutputMode::Auto
    @output_schema : JSON::Any? = nil
    @concurrency : Int32 = 1
    @tool_context : Tool::ToolContext = Tool::ToolContext.new
    @tool_server_handle : ToolServerHandle?
    @record_content_telemetry : Bool = false
    @chat_history : Array(Completion::Message)? = nil
    @static_tools : Array(Completion::ToolDefinition) = [] of Completion::ToolDefinition
    @hooks : Array(AgentHook) = [] of AgentHook
    @previous_model : M? = nil

    def initialize(@model : M)
    end

    # -- Public getters (for PromptRequest delegation) --

    def max_turns : Int32
      @max_turns
    end

    def concurrency : Int32
      @concurrency
    end

    def chat_history : Array(Completion::Message)?
      @chat_history
    end

    # -- Public setters (builder pattern) --

    def max_turns(v : Int32) : self
      @max_turns = v; self
    end

    def max_invalid_tool_call_retries(v : Int32) : self
      @max_invalid_tool_call_retries = v; self
    end

    # How many consecutive turns may answer a malformed call before the run
    # fails; `nil` sets no limit (upstream
    # `RunSpec::max_consecutive_malformed_tool_calls`).
    def max_consecutive_malformed_tool_calls(v : Int32?) : self
      @max_consecutive_malformed_tool_calls = v; self
    end

    # How many times a completion that ended in a retryable provider failure is
    # re-issued inside the run (upstream #2500). Defaults to 3.
    def provider_retries(v : Int32) : self
      @provider_retries = v; self
    end

    def tool_concurrency(v : Int32) : self
      @concurrency = v > 0 ? v : 1
      self
    end

    def add_hook(h : AgentHook) : self
      @hooks << h; self
    end

    # Replaces this runner's default candidate. The runner owns a snapshot, so
    # an already-issued attempt continues on the model it selected.
    def using_model(model : M) : self
      @model = model
      self
    end

    def tool_choice(v : Completion::ToolChoice) : self
      @tool_choice = v; self
    end

    def without_tool_choice : self
      @tool_choice = nil; self
    end

    def preamble(v : String) : self
      @preamble = v; self
    end

    def without_preamble : self
      @preamble = nil; self
    end

    def temperature(v : Float64) : self
      @temperature = v; self
    end

    def without_temperature : self
      @temperature = nil; self
    end

    def max_tokens(v : UInt64) : self
      @max_tokens = v; self
    end

    def without_max_tokens : self
      @max_tokens = nil; self
    end

    def output_tool(
      name : String,
      description : String = Crig::StructuredOutput::OUTPUT_TOOL_DESCRIPTION,
      augment_preamble : Bool = true,
    ) : self
      @output_tool_name = name
      @output_tool_description = description
      @augment_output_preamble = augment_preamble
      self
    end

    def ignore_unhandled_invalid_tool_calls : self
      @ignore_unhandled_invalid_tool_calls = true
      self
    end

    def output_schema(v : JSON::Any?) : self
      @output_schema = v; self
    end

    def output_mode(v : OutputMode) : self
      @output_mode = v; self
    end

    # Opt into recording sensitive model/tool content on GenAI spans
    # (upstream `record_content_telemetry`).
    def record_content_telemetry(enabled : Bool) : self
      @record_content_telemetry = enabled; self
    end

    def tool_server_handle(h : ToolServerHandle) : self
      @tool_server_handle = h; self
    end

    def tool_context(v : Tool::ToolContext) : self
      @tool_context = v; self
    end

    def chat_history(v : Array(Completion::Message)?) : self
      @chat_history = v; self
    end

    def static_tools(v : Array(Completion::ToolDefinition)) : self
      @static_tools = v; self
    end

    def static_context(v : Array(Completion::Request::Document)) : self
      @static_context = v; self
    end

    def additional_params(v : JSON::Any) : self
      @additional_params = v; self
    end

    def without_additional_params : self
      @additional_params = nil; self
    end

    def run(prompt : Completion::Message) : PromptResponse
      @previous_model = nil
      ctx = HookContext.new(is_streaming: false, agent_name: @agent_name)
      run = build_run(prompt)

      loop do
        step = run.next_step
        error_history = run.full_history
        case step.kind
        in .call_model? then drive_call_model(ctx, run, step, error_history)
        in .call_tools? then drive_call_tools(ctx, run, step, error_history)
        in .done?
          response = step.response
          return response if response
          raise Completion::PromptError.prompt_cancelled(error_history, "done step without response")
        end
      end
    end

    def stream(prompt : Completion::Message) : Channel(StreamItem)
      ch = Channel(StreamItem).new(16)
      spawn do
        stream_loop(prompt, ch)
      rescue ex : Completion::PromptError
        ch.send(StreamError.new(ex))
      rescue ex : Exception
        ch.send(StreamError.new(ex))
      ensure
        ch.close
      end
      ch
    end

    private def build_run(prompt : Completion::Message) : AgentRun
      run = AgentRun.new(prompt)
        .max_turns(@max_turns)
        .max_invalid_tool_call_retries(@max_invalid_tool_call_retries)
      run.max_consecutive_malformed_tool_calls = @max_consecutive_malformed_tool_calls
      if history = @chat_history
        run.with_history(history)
      end
      if tc = @tool_choice
        run.with_tool_choice(tc)
      end
      if otn = @output_tool_name
        run.with_output_tool_name(otn)
      elsif @output_schema && @output_mode != OutputMode::Native && @output_mode != OutputMode::Prompted
        # Derive the collision-safe synthetic output tool name so the run can
        # intercept it, matching the name advertised by the request builder.
        tool_names = (@static_tools || [] of Completion::ToolDefinition).map(&.name.to_s)
        if tsh = @tool_server_handle
          tool_names += tsh.get_tool_defs(nil).map(&.name.to_s)
        end
        taken = tool_names.to_set
        run.with_output_tool_name(Crig::StructuredOutput.output_tool_name { |name| taken.includes?(name) })
      end
      run.with_output_validation(@output_schema, 0) if @output_schema
      run
    end

    private def stream_loop(prompt, ch)
      @previous_model = nil
      ctx = HookContext.new(is_streaming: true, agent_name: @agent_name)
      run = build_run(prompt)

      loop do
        step = run.next_step
        error_history = run.full_history
        case step.kind
        in .call_model?
          turn = step.turn || 0
          sprompt = step.prompt || raise "Bug: call_model step without prompt"
          shistory = step.history || raise "Bug: call_model step without history"
          ctx.turn = turn

          call_event = StepEvent.completion_call(sprompt.rag_text || "", turn)
          patch = dispatch_completion_call_hook(ctx, call_event, error_history)

          model = select_model(ctx, sprompt, shistory, patch, error_history)
          prepared = prepare_completion_request(model, sprompt, shistory, patch)
          builder = prepared.builder
          request = builder.build
          @previous_model = model

          # Trace: chat span (matching upstream source.open_chat_span)
          span = open_chat_span(builder, request)

          driver = build_streamed_driver(run, prepared, request, ctx, ch, error_history)
          outcome = drive_streamed_model(driver, model, request)

          # Record the turn on the span: the reply's usage and, when content
          # telemetry is on, the assembled assistant content.
          record_streamed_response_on_span(span, outcome)
          span.end_span

          case outcome.kind
          in .committed?
            if retried = settle_streamed_turn(ctx, run, outcome, request, sprompt, error_history)
              ch.send(StreamModelTurnRetried.new(retried))
            end
          in .recovered?
            # A repaired call is a recovered turn: neither the response hook
            # nor `ModelTurnFinished` fires for it.
            run.advance_model_turn
          in .abandoned?
            # The run already holds the corrective messages and prepares its
            # next request on the following step.
          end
        in .call_tools?
          calls = step.calls || raise "Bug: call_tools step without calls"
          # The turn committed its calls: every one it routes to execution is
          # reported, whether or not its body runs (a hook skip still reports it).
          ch.send(StreamToolCalls.new(calls.map(&.tool_call)))
          run.count_malformed_tool_calls(calls)
          results = execute_tools(ctx, run, true, calls, error_history)
          results.each do |result_item|
            if tr = result_item.tool_result
              text = tr.content.compact_map { |part| part.text.try(&.text) }.join
              ch.send(StreamToolResult.new(tr.name.to_s, text, tr.call.wire))
            end
          end
          run.tool_results(results)
          ch.send(StreamToolExecutionCommitted.new(calls.map(&.tool_call), results))
        in .done?
          response = step.response
          ch.send(StreamDone.new(response)) if response
          break
        end
      end
    end

    # The driver for one streamed model turn: content is emitted as it arrives,
    # and every streaming observation (text, reasoning, a call's whole
    # arguments) is dispatched through the hook stack first.
    private def build_streamed_driver(run, prepared, request, ctx, ch, error_history) : StreamedTurnDriver
      executable, allowed = tool_name_sets(prepared, request)
      StreamedTurnDriver.new(
        run,
        StreamedTurnAssembler.new(executable, allowed),
        ->(item : DriveItem) { ch.send(item) },
        ->(delta : String, aggregated : String) do
          dispatch_text_delta_hook(ctx, delta, aggregated, error_history)
        end,
        ->(event : ReasoningDelta) do
          dispatch_reasoning_delta_hook(ctx, event, error_history)
        end,
        ->(part : Streaming::Part, tool_name : String, delta : String, aggregated : String) do
          dispatch_tool_call_delta_hook(ctx, part, tool_name, delta, aggregated, error_history)
        end,
        ->(partial : PartialStreamedTurn, invalid : StreamedInvalidToolCall) do
          resolve_streamed_invalid(ctx, run, partial, invalid)
        end,
      )
    end

    # What the model was offered and may call, from the prepared request. A
    # model can contribute its own tool definitions (the port's test models
    # do); the request is then the only record of what it was offered, so its
    # tools stand in for the runner-declared catalog.
    private def tool_name_sets(prepared, request) : Tuple(Set(String), Set(String))
      if prepared.executable_tool_names.empty?
        offered = (request.tools ? request.tools.map(&.name.to_s) : [] of String).to_set
        {offered, offered}
      else
        {prepared.executable_tool_names, prepared.allowed_tool_names}
      end
    end

    # Drive the model's lazy indexed stream. Canonical models can also fail
    # before returning a stream; their typed malformed-input error enters the
    # same recovery seam.
    private def drive_streamed_model(driver : StreamedTurnDriver, model : M, request) : StreamedTurnOutcome
      begin
        stream = open_stream(model, request)
      rescue ex : Crig::ProviderError
        detail = ex.malformed_input
        raise ex unless detail
        return driver.drive_malformed(detail)
      end
      driver.drive(stream)
    end

    # Open a reply, re-issuing a retryable provider failure over the same
    # request up to `provider_retries` times (upstream #2500). Nothing is
    # re-dispatched and no turn is spent: the lost attempt leaves no utterance.
    #
    # A retryable provider failure is re-issued; every other failure is raised
    # unchanged.
    private def open_stream(model : M, request)
      retries = 0
      loop do
        return model.stream(request)
      rescue ex : Crig::ProviderError
        raise ex unless ex.retryable?

        retries += 1
        raise ex if retries > @provider_retries
      end
    end

    # Ask the invalid-tool hook stack what to do with a call rejected
    # mid-stream; a hook's answer wins, and the runner's policy applies only
    # when every hook declines (upstream's `has_hooks`/policy order).
    private def resolve_streamed_invalid(ctx, run, partial : PartialStreamedTurn, invalid : StreamedInvalidToolCall) : StreamedResolution
      event = StepEvent.tool_call(invalid.tool_call.function.name, nil, "", invalid.args || "")
      action = dispatch_invalid_tool_call_hook(ctx, event)
      unless action
        return run.ignore_streamed_invalid_tool_call if @ignore_unhandled_invalid_tool_calls

        return run.resolve_streamed_invalid_tool_call(partial, invalid, InvalidToolCallHookAction.fail)
      end

      case action.kind
      in .fail?
        run.resolve_streamed_invalid_tool_call(partial, invalid, InvalidToolCallHookAction.fail)
      in .retry?
        run.resolve_streamed_invalid_tool_call(
          partial, invalid, InvalidToolCallHookAction.retry(action.feedback || "try again"))
      in .repair?
        run.resolve_streamed_invalid_tool_call(
          partial, invalid, InvalidToolCallHookAction.repair(action.tool_name || invalid.tool_call.function.name.to_s))
      in .skip?
        run.resolve_streamed_invalid_tool_call(
          partial, invalid, InvalidToolCallHookAction.skip(action.reason || "skipped"))
      in .stop?
        run.resolve_streamed_invalid_tool_call(
          partial, invalid, InvalidToolCallHookAction.stop(action.reason || "terminated"))
      end
    end

    # The hooks' view of a committed streamed turn: the response observer, then
    # `ModelTurnFinished`, whose answer advances, retries or stops the run.
    # Returns the one-based turn a hook rejected for retry, so the streaming
    # caller can report it; `nil` for an accepted turn.
    private def settle_streamed_turn(
      ctx,
      run,
      outcome : StreamedTurnOutcome,
      request,
      sprompt,
      error_history : Array(Completion::Message),
    ) : Int32?
      if metadata = outcome.metadata
        @hooks.each do |hook|
          action = hook.on_stream_response_finish(ctx, StepEvent.stream_response_finish(metadata))
          if action.kind.stop?
            raise Completion::PromptError.prompt_cancelled(error_history, action.reason || "terminated")
          end
        end
        resp_event = StepEvent.completion_response(sprompt.rag_text || "", metadata, choice_text(outcome.choice))
        dispatch_completion_response_hook(ctx, resp_event, error_history)
      end

      event = ModelTurnFinished.new(
        ctx.turn,
        outcome.choice,
        outcome.usage,
        outcome.metadata,
        request.max_tokens.try(&.to_u64),
      )
      action = dispatch_model_turn_finished_hook(ctx, event)
      case action.kind
      in .cont?
        run.advance_model_turn
        nil
      in .retry?
        # A hook-rejected turn: its deltas were provisional, and the consumer is
        # told which turn is being retried (upstream `ModelTurnRetried`).
        run.retry_model_turn(action.feedback)
        ctx.turn
      in .stop?
        raise Completion::PromptError.prompt_cancelled(error_history, action.reason || "terminated")
      end
    end

    private def record_streamed_response_on_span(span : Span, outcome : StreamedTurnOutcome) : Nil
      if @record_content_telemetry
        span.record_model_output(outcome.choice, true)
      end
      span.record_token_usage(outcome.usage) if outcome.usage.responds_to?(:token_usage)
      if (metadata = outcome.metadata) && (response_id = metadata.identity.response_id)
        span.set_attribute(Telemetry::GEN_AI_RESPONSE_ID, response_id)
      end
    end

    private def drive_call_model(ctx, run, step, error_history)
      turn = step.turn || 0
      sprompt = step.prompt || raise "Bug: call_model step without prompt"
      shistory = step.history || raise "Bug: call_model step without history"
      ctx.turn = turn

      # 1. Dispatch CompletionCall hook (matching upstream: resolve_completion_call)
      call_event = StepEvent.completion_call(sprompt.rag_text || "", turn)
      patch = dispatch_completion_call_hook(ctx, call_event, error_history)

      # 2. Build request (matching upstream: build_prepared_completion_request)
      model = select_model(ctx, sprompt, shistory, patch, error_history)
      prepared = prepare_completion_request(model, sprompt, shistory, patch)
      builder = prepared.builder
      request = builder.build

      # Trace: chat span (matching upstream source.open_chat_span)
      span = open_chat_span(builder, request)

      # 3. Call model
      response = call_model(model, request)
      @previous_model = model

      # Record response on span
      record_response_on_span(span, response)
      span.end_span

      # 4. Park the canonical turn, answer every invalid call it reports, then
      # let the hooks accept/retry/stop it before it is committed. A turn a
      # repaired (or skipped) call recovered fires neither the response
      # observer nor `ModelTurnFinished` (upstream settles after resolution and
      # before the turn is accepted). The cap is the exact request field sent to
      # the provider after agent, runner, and RequestPatch resolution.
      executable, allowed = tool_name_sets(prepared, request)
      turn_data = ModelTurn.new(
        response_id: response.origin.response_id,
        choice: response.choice,
        usage: response.usage,
        executable_tool_names: executable.to_a,
        allowed_tool_names: allowed.to_a,
        response_metadata: response.metadata)
      run.record_model_response(turn_data)
      outcome = run.resolve_model_turn
      while outcome.kind.needs_resolution?
        outcome = resolve_invalid_outcome(ctx, run, outcome)
      end
      return if outcome.kind.turn_retried?

      # A recovered turn skips the hooks and is accepted as it stands.
      commit = outcome.response_hook_suppressed? || settle_buffered_turn(
        ctx, run, response, request.max_tokens.try(&.to_u64), sprompt, error_history)
      run.commit_model_turn if commit
    end

    private def drive_call_tools(ctx, run, step, error_history)
      calls = step.calls || raise "Bug: call_tools step without calls"
      run.count_malformed_tool_calls(calls)
      results = execute_tools(ctx, run, false, calls, error_history)
      run.tool_results(results)
    end

    # Re-issue a completion that ended in a retryable provider failure over the
    # same request, up to `provider_retries` times (upstream #2500). Nothing is
    # re-dispatched and no turn is spent: the lost attempt leaves no utterance.
    # A non-retryable failure, or an exhausted budget, is raised unchanged.
    private def call_model(model : M, request)
      retries = 0
      loop do
        return model.responds_to?(:completion) ? model.completion(request) : model.call(request)
      rescue ex : Crig::ProviderError
        raise ex unless ex.retryable?

        retries += 1
        raise ex if retries > @provider_retries
      end
    end

    private def open_chat_span(builder, request) : Span
      input_json = if @record_content_telemetry
                     Crig::Telemetry::SemanticContent.input_messages(
                       request.messages_for_telemetry
                     )
                   end
      Span.chat_span(
        "rig",
        request.model || "unknown",
        builder.preamble,
        input_json,
        @record_content_telemetry,
      )
    end

    private def record_response_on_span(span : Span, response) : Nil
      if @record_content_telemetry
        span.record_model_output(response.choice.to_a, true)
      end
      if response.responds_to?(:raw_response) && (raw = response.raw_response).responds_to?(:get_response_id)
        span.record_response_metadata(raw)
      end
      span.record_token_usage(response.usage) if response.usage.responds_to?(:token_usage)
    end

    private def prepare_completion_request(model : M, sprompt, shistory, patch : RequestPatch?) : PreparedCompletionRequest(M)
      tool_defs = (@static_tools || [] of Completion::ToolDefinition) + begin
        if tsh = @tool_server_handle
          tsh.get_tool_defs(nil)
        else
          [] of Completion::ToolDefinition
        end
      end

      PreparedCompletionRequest(typeof(model)).build(
        model: model,
        prompt: sprompt,
        chat_history: shistory,
        preamble: @preamble,
        static_context: @static_context,
        temperature: @temperature,
        max_tokens: @max_tokens.try(&.to_i64),
        additional_params: @additional_params,
        tool_choice: @tool_choice,
        tool_defs: tool_defs,
        output_schema: @output_schema,
        output_mode: @output_mode,
        committed_output_tool: @output_tool_name,
        patch: patch,
        output_tool_description: @output_tool_description,
        augment_output_preamble: @augment_output_preamble,
      )
    end

    private def select_model(ctx, prompt : Completion::Message, history : Array(Completion::Message), patch : RequestPatch?, error_history : Array(Completion::Message)) : M
      {% if M == Crig::ModelHandle %}
        candidate = @model
        @hooks.each do |hook|
          event = ModelSelection.new(prompt, history, patch, @previous_model, @model, candidate)
          action = hook.on_model_select(ctx, event)
          case action.kind
          in .cont?
          in .select? then candidate = action.model.not_nil!
          in .stop?   then raise Completion::PromptError.prompt_cancelled(error_history, action.reason || "routing denied")
          end
        end
        candidate
      {% else %}
        @model
      {% end %}
    end

    private def choice_text(choice : Array(Completion::AssistantContent)) : String
      choice.flat_map { |i| i.text.try(&.text) || [""] }.join
    end

    private def dispatch_completion_call_hook(ctx, event, error_history : Array(Completion::Message)) : RequestPatch?
      merged : RequestPatch? = nil
      @hooks.each do |hook|
        action = hook.on_completion_call(ctx, event)
        case action.kind
        in .cont? then next
        in .patch_request?
          if p = action.patch
            merged = merged ? merged.merge(p) : p
          end
        in .stop? then raise Completion::PromptError.prompt_cancelled(error_history, action.reason || "terminated")
        end
      end
      merged
    end

    private def dispatch_hook(ctx, event, error_history : Array(Completion::Message)) : Nil
      @hooks.each do |hook|
        action = hook.on_observation(ctx, event)
        if action.kind.stop?
          raise Completion::PromptError.prompt_cancelled(error_history, action.reason || "terminated")
        end
      end
    end

    # Completion responses have a dedicated observer so hooks can consume the
    # normalized provider metadata without switching on a generic event kind.
    # Keep the same registration-order, first-stop semantics as observations.
    private def dispatch_completion_response_hook(ctx, event, error_history : Array(Completion::Message)) : Nil
      @hooks.each do |hook|
        action = hook.on_completion_response(ctx, event)
        if action.kind.stop?
          raise Completion::PromptError.prompt_cancelled(error_history, action.reason || "terminated")
        end
      end
    end

    private def dispatch_text_delta_hook(ctx, delta : String, aggregated : String, error_history : Array(Completion::Message)) : Nil
      event = StepEvent.text_delta(delta, aggregated)
      @hooks.each do |hook|
        action = hook.on_text_delta(ctx, event)
        if action.kind.stop?
          raise Completion::PromptError.prompt_cancelled(error_history, action.reason || "terminated")
        end
      end
    end

    # A reasoning fragment and a call's arguments are observations too: the
    # first stop cancels the run before the fragment reaches the consumer, and
    # later hooks are never dispatched. A call's part identifies it while it
    # streams, exactly as upstream reports it.
    private def dispatch_reasoning_delta_hook(ctx, event : ReasoningDelta, error_history : Array(Completion::Message)) : Nil
      @hooks.each do |hook|
        action = hook.on_reasoning_delta(ctx, event)
        if action.kind.stop?
          raise Completion::PromptError.prompt_cancelled(error_history, action.reason || "terminated")
        end
      end
    end

    private def dispatch_tool_call_delta_hook(
      ctx,
      part : Streaming::Part,
      tool_name : String,
      delta : String,
      aggregated : String,
      error_history : Array(Completion::Message),
    ) : Nil
      event = StepEvent.tool_call_delta(nil, part.index.to_s, tool_name, delta, aggregated, part)
      @hooks.each do |hook|
        action = hook.on_tool_call_delta(ctx, event)
        if action.kind.stop?
          raise Completion::PromptError.prompt_cancelled(error_history, action.reason || "terminated")
        end
      end
    end

    # The hooks' view of a resolved buffered turn: the response observer, then
    # `ModelTurnFinished`, which may accept, retry or stop it. Returns whether
    # the turn is still the accepted one — a retried turn is not committed.
    private def settle_buffered_turn(
      ctx,
      run,
      response,
      max_tokens : UInt64?,
      sprompt,
      error_history : Array(Completion::Message),
    ) : Bool
      resp_event = StepEvent.completion_response(
        sprompt.rag_text || "", response.metadata, choice_text(response.choice))
      dispatch_completion_response_hook(ctx, resp_event, error_history)

      event = ModelTurnFinished.new(
        ctx.turn,
        response.choice,
        response.usage,
        response.metadata,
        max_tokens,
      )
      action = dispatch_model_turn_finished_hook(ctx, event)
      case action.kind
      in .cont?
        true
      in .retry?
        run.retry_model_turn(action.feedback)
        false
      in .stop?
        raise Completion::PromptError.prompt_cancelled(error_history, action.reason || "terminated")
      end
    end

    private def dispatch_model_turn_finished_hook(ctx, event : ModelTurnFinished) : ModelTurnAction
      @hooks.each do |hook|
        action = hook.on_model_turn_finished(ctx, event)
        return action unless action.kind.cont?
      end
      ModelTurnAction.cont
    end

    private def execute_tools(ctx, run, streaming : Bool, calls : Array(PendingToolCall), error_history : Array(Completion::Message)) : Array(Completion::UserContent)
      if @concurrency <= 1 || calls.size <= 1
        execute_tools_sequential(ctx, run, streaming, calls, error_history)
      else
        execute_tools_concurrent(ctx, run, streaming, calls, error_history)
      end
    end

    private def execute_tools_sequential(ctx, run, streaming : Bool, calls : Array(PendingToolCall), error_history : Array(Completion::Message)) : Array(Completion::UserContent)
      calls.map { |call| execute_single_call(ctx, run, streaming, call, error_history) }
    end

    private def execute_single_call(ctx, run, streaming : Bool, call : PendingToolCall, error_history : Array(Completion::Message)) : Completion::UserContent
      tc = call.tool_call
      if raw = tc.function.invalid_arguments
        return answer_malformed_tool_call(ctx, run, streaming, tc, raw, error_history)
      end
      tool_name = tc.function.name.to_s
      args = tc.function.arguments.to_json

      call_event = StepEvent.tool_call(tool_name, tc.id.provider.try(&.as_str), tc.id.wire, args)
      effective_args, skip_reason = dispatch_tool_call_hook(ctx, call_event, error_history)

      if reason = skip_reason
        # Tool was skipped by hook — produce synthetic result without executing
        content = OneOrMany(Completion::ToolResultContent).one(Completion::ToolResultContent.text(reason))
        return Completion::UserContent.new(Completion::UserContent::Kind::ToolResult, tool_result: tc.error_result(content.to_a))
      end

      result_text = execute_single_tool(tool_name, effective_args)

      result_event = StepEvent.tool_result(tool_name, tc.id.provider.try(&.as_str), tc.id.wire, args, result_text)
      effective_result = dispatch_tool_result_hook(ctx, result_event, error_history)

      content = Completion::ToolResultContent.from_tool_output(effective_result)
      Completion::UserContent.new(Completion::UserContent::Kind::ToolResult, tool_result: tc.result(content.to_a))
    end

    # A known-name call whose arguments are not a JSON object: the invalid-call
    # hook decides (upstream `run_single_tool`'s `answer_malformed_tool_call`),
    # and the default answer is the safe feedback that never executes the call.
    private def answer_malformed_tool_call(
      ctx,
      run,
      streaming : Bool,
      tc : Completion::ToolCall,
      raw : String,
      error_history : Array(Completion::Message),
    ) : Completion::UserContent
      action = run.malformed_tool_call_context(tc, streaming).try do |context|
        dispatch_invalid_tool_call_hook(ctx, StepEvent.invalid_tool_call(context))
      end

      case action.try(&.kind)
      when .nil?
        Transcript.tool_result_message(
          tc.id, tc.function.name, Transcript.invalid_arguments_feedback(tc.function.name, raw))
      when .retry?
        Transcript.tool_result_message(
          tc.id, tc.function.name,
          action.try(&.feedback) || Transcript.invalid_arguments_feedback(tc.function.name, raw))
      when .skip?
        reason = action.try(&.reason) || "skipped"
        Transcript.tool_result_message(tc.id, tc.function.name, reason)
      when .stop?
        raise Completion::PromptError.prompt_cancelled(error_history, action.try(&.reason) || "terminated")
      else # fail or repair: the turn cannot answer the call
        raise Completion::PromptError.completion_error(Crig::ProviderError.response(
          "tool `#{tc.function.name}` was called with arguments that are not a JSON object: " \
          "#{Crig::AgentRun.arguments_parse_error(raw)}"))
      end
    end

    private def execute_tools_concurrent(ctx, run, streaming : Bool, calls : Array(PendingToolCall), error_history : Array(Completion::Message)) : Array(Completion::UserContent)
      results = Array(Completion::UserContent?).new(calls.size, nil)
      first_error = Atomic(Completion::PromptError?).new(nil)
      terminating = Atomic(Bool).new(false)
      sem = Channel(Bool).new(@concurrency)
      wg = WaitGroup.new(calls.size)

      calls.each_with_index do |call, index|
        spawn do
          sem.send(true)
          if terminating.get
            sem.receive; wg.done; next
          end
          begin
            results[index] = execute_single_call(ctx, run, streaming, call, error_history)
          rescue ex : Completion::PromptError
            first_error.compare_and_set(nil, ex)
            terminating.set(true)
          rescue ex : Exception
            first_error.compare_and_set(nil, Completion::PromptError.prompt_cancelled(error_history, ex.message || "tool error"))
            terminating.set(true)
          end
          sem.receive; wg.done
        end
      end
      wg.wait
      if err = first_error.get
        raise err
      end
      results.compact_map { |result| result }
    end

    private def dispatch_tool_call_hook(ctx, event, error_history : Array(Completion::Message)) : {String, String?}
      effective = event.args || ""
      @hooks.each do |hook|
        action = hook.on_tool_call(ctx, event)
        case action.kind
        in .cont? then next
        in .rewrite?
          if a = action.args
            effective = a.to_json
            # Subsequent hooks observe the rewritten arguments (upstream order).
            event = StepEvent.tool_call(event.tool_name || "", event.tool_call_id, event.internal_call_id || "", effective)
          end
        in .stop? then return {effective, action.reason}
        end
      end
      {effective, nil}
    end

    private def dispatch_tool_result_hook(ctx, event, error_history : Array(Completion::Message)) : String
      effective = event.result || ""
      @hooks.each do |hook|
        action = hook.on_tool_result(ctx, event)
        case action.kind
        in .cont? then next
        in .rewrite?
          if output = action.output
            if text = output.as_text
              effective = text
              # Subsequent hooks observe the rewritten result (upstream order).
              event = StepEvent.tool_result(event.tool_name || "", event.tool_call_id, event.internal_call_id || "", event.args || "", effective)
            end
          end
        in .stop? then raise Completion::PromptError.prompt_cancelled(error_history, action.reason || "terminated")
        end
      end
      effective
    end

    private def execute_single_tool(name : String, args : String) : String
      if tsh = @tool_server_handle
        result = tsh.execute(name, args, @tool_context)
        result.output.render
      else
        "#{name}_result(#{args})"
      end
    rescue ex
      ex.to_s
    end

    # Answer one invalid call the parked turn reported: the hook decides and
    # the run applies it, returning what the turn needs next
    # (upstream's `NeedsResolution` loop).
    private def resolve_invalid_outcome(ctx, run, outcome : ModelTurnOutcome) : ModelTurnOutcome
      context = outcome.context || raise "Bug: needs_resolution without context"

      invalid_event = StepEvent.tool_call(context.tool_name, nil, "", context.args || "")
      action = dispatch_invalid_tool_call_hook(ctx, invalid_event)
      unless action
        # Every hook declined: the runner's policy, as upstream applies it
        # (`UnhandledInvalidToolCall`: `Ignore` drops the call, `Fail` reports
        # it).
        return run.ignore_invalid_tool_call if @ignore_unhandled_invalid_tool_calls

        raise Completion::PromptError.unknown_tool_call(
          context.tool_name, context.available_tools, context.allowed_tools, context.chat_history)
      end

      case action.kind
      in .fail?
        raise Completion::PromptError.unknown_tool_call(
          context.tool_name, context.available_tools, context.allowed_tools, context.chat_history)
      in .retry?
        run.resolve_invalid_tool_call(
          InvalidToolCallHookAction.retry(action.feedback || "try again"))
      in .repair?
        run.resolve_invalid_tool_call(
          InvalidToolCallHookAction.repair(action.tool_name || context.tool_name))
      in .skip?
        run.resolve_invalid_tool_call(
          InvalidToolCallHookAction.skip(action.reason || "skipped"))
      in .stop?
        raise Completion::PromptError.prompt_cancelled(
          context.chat_history, action.reason || "terminated")
      end
    end

    # The first hook with an opinion decides; nil means every hook declined and
    # the runner's unhandled-call policy applies (upstream's
    # `Option<InvalidToolCallAction>`).
    private def dispatch_invalid_tool_call_hook(ctx, event) : InvalidToolCallAction?
      @hooks.each do |hook|
        action = hook.on_invalid_tool_call(ctx, event)
        return action if action
      end
      nil
    end
  end
end
