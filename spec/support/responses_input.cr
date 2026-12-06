# The native Responses input items for `history`: the wire's own input builder
# over prepared history, so a cell asserts what the encoder actually sends.
#
# A tool result only pairs with a call the history states, so a history holding
# a result alone is joined with a synthetic call for it — the same pairing a
# runtime's saved history has.
def responses_input_items(
  history : Array(Crig::Completion::Message),
  model : String = "gpt-4o",
) : Array(JSON::Any)
  wire = Crig::Providers::OpenAI::OpenAIConfig
    .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "key")
    .responses(model)
  history = responses_input_pair_results(history)
  # The adapter keeps a tool exchange only where the request advertises tools,
  # so every name the history states is declared here.
  names = Set(String).new
  history.each do |message|
    message.content.each do |part|
      case content = part
      when Crig::Completion::AssistantContent
        content.tool_call.try { |call| names << call.function.name.to_s }
      when Crig::Completion::UserContent
        content.tool_result.try { |result| names << result.name.to_s }
      end
    end
  end
  tools = names.map { |name| Crig::Completion::ToolDefinition.new(name, name, JSON.parse(%({"type":"object"}))) } +
          wire.tools.map { |tool| Crig::Completion::ToolDefinition.new(tool.name, tool.description, tool.parameters) }
  request = Crig::Completion::Request::CompletionRequest.new(
    chat_history: history,
    tools: tools,
  )
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  Crig::Providers::OpenAI::ResponsesInput
    .new(wire.replay_target, wire.tools, false)
    .items(prepared.chat_history_with_documents, model)
end

# `history` with a call stated before every result whose call it does not state
# (the pinned adapter pairs a result with its call, and drops an orphan).
def responses_input_pair_results(history : Array(Crig::Completion::Message)) : Array(Crig::Completion::Message)
  stated = Set(String).new
  paired = [] of Crig::Completion::Message
  history.each do |message|
    if message.role.assistant?
      message.content.each do |part|
        if call = part.as?(Crig::Completion::AssistantContent).try(&.tool_call)
          stated << call.id.wire
        end
      end
      paired << message
      next
    end
    calls = message.content.compact_map do |part|
      part.as?(Crig::Completion::UserContent).try(&.tool_result).try do |result|
        result unless stated.includes?(result.call.wire)
      end
    end
    unless calls.empty?
      paired << Crig::Completion::Message.new(
        Crig::Completion::Message::Role::Assistant,
        calls.map do |result|
          Crig::Completion::AssistantContent.new(
            Crig::Completion::AssistantContent::Kind::ToolCall,
            tool_call: Crig::Completion::ToolCall.new(result.call, Crig::Completion::ToolFunction.new(result.name, JSON.parse("{}"))),
          ).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
        end,
      )
      calls.each { |result| stated << result.call.wire }
    end
    paired << message
  end
  paired
end
