require "../../spec_helper"

# Upstream #2447: a streamed turn whose tool call closes with input that is not
# JSON must not end the run by itself. The engine feeds the provider's typed
# `MalformedToolInput` into the same invalid-tool recovery it offers for an
# unknown name. One cell per action, each proving what the *model* sees on the
# next request — the observable contract — and that the default is fail-fast.
#
# Ported from `crates/rig-agent/src/agent/streaming/malformed_tool_args_tests.rs`
# through the runner's streamed surface: the driver, its hook dispatch and the
# abandoned-turn drain, not the sans-IO seam (see
# `streamed_invalid_recovery_spec.cr` for those cells).
private DRIVER_RAW_ARGS         = %({"x": 2, "y": \u0001)
private DRIVER_MALFORMED_DETAIL = "expected value at line 1 column 15"
private DRIVER_CALL_ID          = "tool_call_1"
private DRIVER_TOOL             = "add"

# A provider reply whose tool call closes with input that is not JSON: the fold
# fails while the reply is drained to build the legacy choice sequence, so the
# error surfaces when the stream is opened rather than while it is iterated
# (documented divergence, `plans/parity.md`).
private def driver_malformed_input : Crig::ProviderError
  Crig::ProviderError.malformed_tool_input(
    Crig::Operation::MalformedToolInput.new(
      DRIVER_TOOL, DRIVER_CALL_ID, DRIVER_RAW_ARGS, DRIVER_MALFORMED_DETAIL)
  )
end

# A reply that streams text and then a call the turn does not allow.
private def driver_unknown_call_reply
  final = Crig::StreamFinal.new(
    "mock", JSON.parse("{}"), Crig::Completion::Usage.new(total_tokens: 1))
  Crig::StreamingCompletionResponse(String).stream_raw_choices(
    [
      Crig::RawStreamingChoice(String).message("let me compute that"),
      Crig::RawStreamingChoice(String).tool_call(
        Crig::RawStreamingToolCall.new("tc_1", "default_api", JSON.parse(%({"x": 2, "y": 3})))),
    ],
    final,
  )
end

# The healthy second turn a model would produce after corrective feedback.
private def driver_recovered_reply
  driver_text_reply("recovered")
end

private def driver_text_reply(text : String, message_id : String? = "msg_2", total_tokens : Int64 = 6)
  final = Crig::StreamFinal.new(
    "mock",
    JSON.parse(%({"total_tokens": 6})),
    Crig::Completion::Usage.new(total_tokens: total_tokens),
    message_id: message_id,
  )
  Crig::StreamingCompletionResponse(String).stream_raw_choices(
    [Crig::RawStreamingChoice(String).message(text)], final)
end

# A model whose first reply ends with the malformed call's error.
private class MalformedFirstTurnModel
  include Crig::Completion::CompletionModel

  getter requests = [] of Crig::Completion::Request::CompletionRequest

  def completion(request : Crig::Completion::Request::CompletionRequest) : Crig::Completion::CompletionResponse(String)
    raise "the streamed runner must not fall back to a unary completion"
  end

  def stream(request : Crig::Completion::Request::CompletionRequest)
    @requests << request
    raise driver_malformed_input if @requests.size == 1

    driver_recovered_reply
  end

  def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
    Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt)
  end
end

# A provider stream that reports the malformed call *while* the reply is read,
# after text already reached the consumer.
private class InBandMalformedStream
  def initialize(@text : String)
    @position = 0
  end

  def next_item : Crig::StreamedAssistantContent(String)?
    if @position.zero?
      @position += 1
      return Crig::StreamedAssistantContent(String).text(@text)
    end

    raise driver_malformed_input
  end

  def message_id : String?
    "msg_1"
  end

  def to_completion_response : Crig::Completion::CompletionResponse(String)
    raise Crig::ProviderError.truncated
  end
end

private class InBandMalformedModel
  include Crig::Completion::CompletionModel

  getter requests = [] of Crig::Completion::Request::CompletionRequest

  def completion(request : Crig::Completion::Request::CompletionRequest) : Crig::Completion::CompletionResponse(String)
    raise "the streamed runner must not fall back to a unary completion"
  end

  def stream(request : Crig::Completion::Request::CompletionRequest)
    @requests << request
    return InBandMalformedStream.new("thinking ") if @requests.size == 1

    driver_recovered_reply
  end

  def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
    Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt)
  end
end

# A model that streams text plus a call the turn does not allow, then answers
# plainly once the call is repaired.
private class RepairedTurnModel
  include Crig::Completion::CompletionModel

  getter requests = [] of Crig::Completion::Request::CompletionRequest

  def completion(request : Crig::Completion::Request::CompletionRequest) : Crig::Completion::CompletionResponse(String)
    raise "the streamed runner must not fall back to a unary completion"
  end

  def stream(request : Crig::Completion::Request::CompletionRequest)
    @requests << request
    return driver_unknown_call_reply if @requests.size == 1

    driver_text_reply("the answer is 5")
  end

  def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
    Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt)
  end
end

# Counts the per-turn hook events a run fires.
private class DriverCountHook
  include Crig::AgentHook

  getter completion_responses = 0
  getter model_turns = 0

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    @completion_responses += 1 if event.kind.completion_response?
    Crig::Flow.cont
  end

  def on_model_turn_finished(ctx : Crig::HookContext, event : Crig::ModelTurnFinished) : Crig::ModelTurnAction
    @model_turns += 1
    Crig::ModelTurnAction.cont
  end
end

# Decides the invalid call's fate and records what the hook was shown.
private class DriverDecideHook
  include Crig::AgentHook

  getter invalid_events = [] of Crig::StepEvent

  def initialize(@action : Crig::InvalidToolCallAction)
  end

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    Crig::Flow.cont
  end

  def on_invalid_tool_call(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::InvalidToolCallAction
    @invalid_events << event
    @action
  end
end

# One streamed run's observable outcome: the items the consumer saw, the error
# that ended it (if any), the requests the model was sent, and the hook.
private def driver_observe(
  action : Crig::InvalidToolCallAction? = nil,
  retries : Int32 = 1,
  model = MalformedFirstTurnModel.new,
  hooks : Array(Crig::AgentHook) = [] of Crig::AgentHook,
)
  runner = Crig::AgentRunner(typeof(model)).new(model)
    .max_turns(3)
    .max_invalid_tool_call_retries(retries)
    .static_tools([driver_tool_definition])
  hook = action ? DriverDecideHook.new(action) : nil
  runner.add_hook(hook) if hook
  hooks.each { |extra| runner.add_hook(extra) }

  channel = runner.stream(Crig::Completion::Message.user("add 2 and something"))
  items = [] of Crig::DriveItem
  error = nil.as(Exception?)
  while item = channel.receive?
    case item
    when Crig::StreamError then error = item.error
    else                        items << item.as(Crig::DriveItem)
    end
  end
  {items: items, error: error, requests: model.requests, hook: hook}
end

private def driver_tool_definition : Crig::Completion::ToolDefinition
  Crig::Completion::ToolDefinition.new(
    DRIVER_TOOL, "adds two numbers", JSON::Any.new({} of String => JSON::Any))
end

# The tool results the model was shown in one request's history.
private def driver_tool_results(history : Array(Crig::Completion::Message)) : Array(Crig::Completion::ToolResult)
  history.flat_map do |message|
    message.content.compact_map do |item|
      case item
      when Crig::Completion::UserContent then item.tool_result
      else                                    nil
      end
    end
  end
end

# Upstream raises `PromptError::Report` for a rejected call, so the failure is
# the report itself: a response failure naming the call, unprefixed.
private def driver_assert_report(error : Exception?)
  error.should_not be_nil
  prompt_error = error.as(Crig::Completion::PromptError)
  prompt_error.kind.report?.should be_true
  report = prompt_error.report.should_not be_nil
  report.kind.should eq(Crig::ErrorKind::Response)
  prompt_error.message.to_s.should start_with(
    "tool call `#{DRIVER_TOOL}` arrived with malformed JSON input"
  )
end

private def driver_executed_anything?(items : Array(Crig::DriveItem)) : Bool
  items.any? { |item| item.is_a?(Crig::StreamToolResult) || item.is_a?(Crig::StreamToolExecutionCommitted) }
end

describe "streamed turn driver" do
  it "fails fast by default with the provider's own report and one request" do
    observed = driver_observe

    driver_executed_anything?(observed[:items]).should be_false
    driver_assert_report(observed[:error])
    observed[:requests].size.should eq(1)
  end

  it "reproduces the report when a hook fails the call" do
    observed = driver_observe(Crig::InvalidToolCallAction.fail)

    driver_assert_report(observed[:error])
    observed[:requests].size.should eq(1)
  end

  it "shows the hook the malformed call's name and raw argument text" do
    observed = driver_observe(Crig::InvalidToolCallAction.fail)
    hook = observed[:hook].as(DriverDecideHook)

    hook.invalid_events.size.should eq(1)
    hook.invalid_events.first.tool_name.should eq(DRIVER_TOOL)
    hook.invalid_events.first.args.should eq(DRIVER_RAW_ARGS)
  end

  it "re-issues the model request with the feedback on retry" do
    observed = driver_observe(Crig::InvalidToolCallAction.retry("arguments were not JSON; try again"))

    observed[:error].should be_nil
    done = observed[:items].find { |item| item.is_a?(Crig::StreamDone) }.as(Crig::StreamDone)
    done.response.output.should eq("recovered")

    requests = observed[:requests]
    requests.size.should eq(2)
    feedback = driver_tool_results(requests[1].chat_history)
    feedback.size.should eq(1)
    feedback.first.call.should eq(DRIVER_CALL_ID)
    feedback.first.content.first.text.not_nil!.text.should contain("not JSON")
  end

  it "feeds the parse failure back on skip and never the raw bytes" do
    observed = driver_observe(Crig::InvalidToolCallAction.skip("add: arguments were not valid JSON"))

    observed[:error].should be_nil
    skipped = observed[:items].find { |item| item.is_a?(Crig::StreamToolResult) }.as(Crig::StreamToolResult)
    skipped.tool_call_id.should eq(DRIVER_CALL_ID)
    skipped.result.should contain("not valid JSON")
    skipped.result.should_not contain(DRIVER_RAW_ARGS)

    requests = observed[:requests]
    requests.size.should eq(2)
    results = driver_tool_results(requests[1].chat_history)
    results.size.should eq(1)
    results.first.call.should eq(DRIVER_CALL_ID)
    results.first.content.first.text.not_nil!.text.should_not contain(DRIVER_RAW_ARGS)
  end

  it "fails closed when a hook tries to repair malformed input" do
    observed = driver_observe(Crig::InvalidToolCallAction.repair(DRIVER_TOOL))

    driver_assert_report(observed[:error])
    observed[:requests].size.should eq(1)
  end

  it "ends the run cleanly when a hook stops it" do
    observed = driver_observe(Crig::InvalidToolCallAction.stop("operator halted"))

    error = observed[:error].as(Crig::Completion::PromptError)
    error.kind.prompt_cancelled?.should be_true
    error.reason.should eq("operator halted")
    observed[:requests].size.should eq(1)
  end

  it "rejects a retry past the invalid-call budget with the original report" do
    observed = driver_observe(Crig::InvalidToolCallAction.retry("try again"), retries: 0)

    driver_assert_report(observed[:error])
    observed[:requests].size.should eq(1)
  end

  it "suppresses the response and turn hooks for a repaired streamed turn" do
    counter = DriverCountHook.new
    observed = driver_observe(
      Crig::InvalidToolCallAction.repair(DRIVER_TOOL),
      model: RepairedTurnModel.new,
      hooks: [counter])

    observed[:error].should be_nil
    done = observed[:items].find { |item| item.is_a?(Crig::StreamDone) }.as(Crig::StreamDone)
    done.response.output.should eq("the answer is 5")

    # The repaired call executes under its replacement name, and the second
    # request carries that name to the model.
    observed[:items].any? { |item| item.is_a?(Crig::StreamToolExecutionCommitted) }.should be_true
    requests = observed[:requests]
    requests.size.should eq(2)
    repaired = requests[1].chat_history.flat_map(&.content).compact_map do |item|
      case item
      when Crig::Completion::AssistantContent then item.tool_call
      else                                         nil
      end
    end
    repaired.map(&.function.name).should eq([DRIVER_TOOL])

    # A repaired turn is a recovered turn: neither the response hook nor
    # `ModelTurnFinished` fires for it, only for the accepted turn after it.
    counter.completion_responses.should eq(1)
    counter.model_turns.should eq(1)
  end

  it "rolls back the text streamed before an in-band malformed call" do
    observed = driver_observe(
      Crig::InvalidToolCallAction.retry("arguments were not JSON; try again"),
      model: InBandMalformedModel.new)

    observed[:error].should be_nil
    deltas = observed[:items].compact_map { |item| item.as?(Crig::StreamTextDelta).try(&.delta) }
    deltas.should eq(["thinking ", "recovered"])

    requests = observed[:requests]
    requests.size.should eq(2)
    assistant = requests[1].chat_history.find { |message| message.role.assistant? }
    assistant.should_not be_nil
    assistant.as(Crig::Completion::Message).content.first.as(Crig::Completion::AssistantContent)
      .text.not_nil!.text.should eq("thinking ")
  end
end
