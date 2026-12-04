require "../../../../spec_helper"

# Ported from `providers/openai/completion/tests.rs`
# (`request_plans_tool_ids_across_namespaces_turns_and_split_user_content`,
# upstream #2617). Synthetic history exercises a collision and a result order
# no live provider elicits reliably: a rig-issued call replays as a
# request-local alias (`tool-<n>`, in order of first appearance) that no
# provider id of the request uses, and every result keeps answering its own
# call.
private def tool_ids_function : Crig::Completion::ToolFunction
  Crig::Completion::ToolFunction.new("test", JSON.parse("{}"))
end

private def tool_ids_assistant(calls : Array(Crig::Completion::ToolCall)) : Crig::Completion::Message
  parts = calls.map do |call|
    Crig::Completion::AssistantContent.new(
      Crig::Completion::AssistantContent::Kind::ToolCall,
      nil,
      call,
    ).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
  end
  Crig::Completion::Message.new(Crig::Completion::Message::Role::Assistant, parts)
end

private def tool_ids_user(parts : Array(Crig::Completion::UserContent)) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::User,
    parts.map { |part| part.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent) },
  )
end

private def tool_ids_body(history : Array(Crig::Completion::Message)) : JSON::Any
  request = Crig::Completion::Request::CompletionRequest.new(chat_history: history)
  wire = chat_wire_config.chat("test")
  encoded = wire.encode(request, Crig::Wire::Mode::Unary)
  JSON.parse(String.new(encoded.body.bytes.not_nil!))
end

describe "OpenAI Chat request-local tool ids (v0.43)" do
  it "plans a rig-issued call's alias around a provider id and keeps results paired" do
    function = tool_ids_function
    # A call rig issued: no provider handle, so its spelling is the request's
    # own. `tool-0` is taken by the provider id below, so the alias must skip.
    generated = Crig::Completion::ToolCall.from_wire("", function)
    real = Crig::Completion::ToolCall.from_wire("tool-0", function)
    # A later turn's call rig issued its own id for.
    later = Crig::Completion::ToolCall.from_wire("", function)

    blank = Crig::OneOrMany(Crig::Completion::ToolResultContent).one(
      Crig::Completion::ToolResultContent.text("")
    )

    body = tool_ids_body([
      tool_ids_assistant([generated, real]),
      tool_ids_user([
        Crig::Completion::UserContent.new(Crig::Completion::UserContent::Kind::ToolResult, tool_result: real.result(blank.to_a)),
        Crig::Completion::UserContent.text("between results"),
        Crig::Completion::UserContent.new(Crig::Completion::UserContent::Kind::ToolResult, tool_result: generated.result(blank.to_a)),
      ]),
      tool_ids_assistant([later]),
      tool_ids_user([
        Crig::Completion::UserContent.new(Crig::Completion::UserContent::Kind::ToolResult, tool_result: later.result(blank.to_a)),
      ]),
    ])

    messages = body["messages"].as_a
    messages.size.should eq(6)

    first = messages[0]["tool_calls"][0]["id"].as_s
    genuine = messages[0]["tool_calls"][1]["id"].as_s
    later_id = messages[4]["tool_calls"][0]["id"].as_s

    genuine.should eq("tool-0")
    first.should_not eq(genuine)
    later_id.should_not eq(first)
    later_id.should_not eq(genuine)

    messages[1]["tool_call_id"].as_s.should eq(genuine)
    messages[3]["tool_call_id"].as_s.should eq(first)
    messages[5]["tool_call_id"].as_s.should eq(later_id)
  end
end
