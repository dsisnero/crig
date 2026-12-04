require "../spec_helper"

# Recording hook for verifying hook dispatch
class RecordHook
  include Crig::AgentHook

  getter events : Array(String) = [] of String

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    case event.kind
    when .completion_call?     then @events << "completion_call"
    when .tool_call?           then @events << "tool_call:#{event.tool_name}"
    when .tool_result?         then @events << "tool_result:#{event.tool_name}"
    when .completion_response? then @events << "completion_response"
    else                            @events << "other:#{event.kind}"
    end
    Crig::Flow.cont
  end
end

# Hook that records text-delta observations.
class TextDeltaHook
  include Crig::AgentHook

  getter deltas : Array(String) = [] of String

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    if event.text_delta?
      @deltas << event.delta.to_s
    end
    Crig::Flow.cont
  end

  def on_text_delta(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::ObservationAction
    @deltas << event.delta.to_s
    Crig::ObservationAction.cont
  end
end

# Simple completion model for testing AgentRunner
class RunnerMockModel
  include Crig::Completion::CompletionModel

  property response_text : String = "hello"
  property tool_call_name : String? = nil
  property tool_call_args : String = "{}"
  property usage : Crig::Completion::Usage = Crig::Completion::Usage.new(output_tokens: 1)
  property call_count : Int32 = 0
  property tool_call_names : Array(String) = [] of String

  def completion(request : Crig::Completion::Request::CompletionRequest) : Crig::Completion::CompletionResponse(String)
    @call_count += 1
    if @tool_call_names.empty? && (name = @tool_call_name)
      if @call_count == 1
        choice = Crig::OneOrMany(Crig::Completion::AssistantContent).one(
          Crig::Completion::AssistantContent.tool_call("call_1", name, JSON.parse(@tool_call_args)))
        return Crig::Completion::CompletionResponse(String).new(choice, @usage, "raw")
      end
    elsif !@tool_call_names.empty? && @call_count == 1
      items = @tool_call_names.map_with_index { |n, i|
        Crig::Completion::AssistantContent.tool_call("call_#{i + 1}", n, JSON.parse(@tool_call_args))
      }
      return Crig::Completion::CompletionResponse(String).new(
        Crig::OneOrMany(Crig::Completion::AssistantContent).many(items), @usage, "raw")
    end
    choice = Crig::OneOrMany(Crig::Completion::AssistantContent).one(
      Crig::Completion::AssistantContent.text(@response_text))
    Crig::Completion::CompletionResponse(String).new(choice, @usage, "raw")
  end

  # The streamed surface drives the provider stream itself, so the mock's
  # stream mirrors its unary reply: one item per assistant content, then the
  # terminal record.
  def stream(request : Crig::Completion::Request::CompletionRequest)
    response = completion(request)
    choices = [] of Crig::RawStreamingChoice(String)
    response.choice.each do |content|
      if text = content.text
        choices << Crig::RawStreamingChoice(String).message(text.text)
      elsif tool_call = content.tool_call
        choices << Crig::RawStreamingChoice(String).tool_call(
          Crig::RawStreamingToolCall.new(tool_call.id.wire, tool_call.function.name, tool_call.function.arguments))
      end
    end
    final = Crig::StreamFinal.new("mock", JSON.parse("{}"), response.usage)
    Crig::StreamingCompletionResponse(String).stream_raw_choices(choices, final)
  end

  def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
    builder = Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt)
    if name = @tool_call_name
      builder = builder.tool(Crig::Completion::ToolDefinition.new(name, "test tool", JSON::Any.new({} of String => JSON::Any)))
    end
    @tool_call_names.each do |n|
      builder = builder.tool(Crig::Completion::ToolDefinition.new(n, "test tool", JSON::Any.new({} of String => JSON::Any)))
    end
    builder
  end
end
