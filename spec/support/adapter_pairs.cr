require "../spec_helper"

# The transcript every adapter's request boundary is checked against (upstream
# `providers/internal/wire_ids/tests.rs::adapter_request`): a rig-issued call,
# a call the provider issued, and a third rig-issued call a turn later, each
# answered out of order across intervening text. Encoding it for one provider
# must spell every call and result as the same wire id — the provider's where
# it issued one, a request-local alias where rig did — so an assistant turn and
# the tool result answering it pair up on the wire.
ADAPTER_PAIRS_SHARED = "call_shared"

private def adapter_pairs_function : Crig::Completion::ToolFunction
  Crig::Completion::ToolFunction.new("test", JSON.parse("{}"))
end

private def adapter_pairs_call(id : String, provider : String? = nil) : Crig::Completion::Message
  call = Crig::Completion::ToolCall.new(
    id,
    adapter_pairs_function,
    provider: provider.try { |value| Crig::Completion::ProviderCallId.new(value) },
  )
  part = Crig::Completion::AssistantContent.new(
    Crig::Completion::AssistantContent::Kind::ToolCall,
    tool_call: call,
  )
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant,
    [part.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
  )
end

private def adapter_pairs_result(id : String, provider : String? = nil) : Crig::Completion::Message
  result = Crig::Completion::ToolResult.new(
    id,
    "possibly_repaired",
    [Crig::Completion::ToolResultContent.text("")],
    provider.try { |value| Crig::Completion::ProviderCallId.new(value) },
  )
  part = Crig::Completion::UserContent.new(
    Crig::Completion::UserContent::Kind::ToolResult,
    tool_result: result,
  )
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::User,
    [part.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
  )
end

def adapter_pairs_request : Crig::Completion::Request::CompletionRequest
  local = Crig.generate_id
  later = Crig.generate_id
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [
      Crig::Completion::Message.system("system"),
      adapter_pairs_call(local),
      adapter_pairs_call(ADAPTER_PAIRS_SHARED, provider: ADAPTER_PAIRS_SHARED),
      adapter_pairs_result(ADAPTER_PAIRS_SHARED, provider: ADAPTER_PAIRS_SHARED),
      Crig::Completion::Message.assistant("intervening text"),
      adapter_pairs_result(local),
      adapter_pairs_call(later),
      adapter_pairs_result(later),
    ],
    max_tokens: 128,
  )
end

private def adapter_pairs_visit(
  value : JSON::Any,
  calls : Array(String),
  results : Array(String),
) : Nil
  case raw = value.raw
  when Array
    value.as_a.each { |entry| adapter_pairs_visit(entry, calls, results) }
  when Hash
    object = value.as_h
    id = adapter_pairs_reference(object)
    if id
      (id.last ? calls : results) << id.first
    end

    # A chat-completions `role: "tool"` message names the call it answers.
    if object["role"]?.try(&.as_s?) == "tool"
      if tool_call_id = object["tool_call_id"]?.try(&.as_s?)
        results << tool_call_id
      end
    end

    # A chat-completions assistant message lists its calls as `tool_calls`.
    if array = object["tool_calls"]?.try(&.as_a?)
      array.each do |call|
        if tool_call_id = call["id"]?.try(&.as_s?)
          calls << tool_call_id
        end
      end
    end

    object.each_value { |entry| adapter_pairs_visit(entry, calls, results) }
  end
end

# The id one object throws into the pairing, and whether it is a call: a
# call-shaped part, a result-shaped part, or nil for every other object.
private def adapter_pairs_reference(object : Hash(String, JSON::Any)) : Tuple(String, Bool)?
  kind = object["type"]?.try(&.as_s?)
  case kind
  when "function_call", "tool_use"
    id = object["call_id"]? || object["id"]?
  when "function_call_output", "function_result"
    id = object["call_id"]?
    return id.try { |value| {value.as_s, false} }
  when "tool_result"
    id = object["tool_use_id"]?
    return id.try { |value| {value.as_s, false} }
  else
    return
  end
  return unless id

  {id.as_s, true}
end

# The pairing every adapter's encoded body must state: three distinct call ids,
# the shared provider id among them, and each result naming the call it
# answers — in the transcript's answer order, not the call order.
def assert_adapter_pairs(body : JSON::Any) : Nil
  calls = [] of String
  results = [] of String
  adapter_pairs_visit(body, calls, results)

  calls.size.should eq(3)
  results.should eq([calls[1], calls[0], calls[2]])
  calls[1].should eq(ADAPTER_PAIRS_SHARED)
  calls.uniq.size.should eq(3)
end
