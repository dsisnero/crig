require "../../../spec_helper"
require "../../../support/history_parity"

# Ported from `providers/internal/wire_ids/tests.rs` (upstream #2613, #2617):
# how a request spells its tool calls' ids on a wire that requires one. A
# provider's id is sent as it is; an id rig issued is spelled as a
# request-local alias `tool-<n>` that no provider id takes, shared by a call
# and its result.
private def wire_ids_function : Crig::Completion::ToolFunction
  Crig::Completion::ToolFunction.new("test", JSON.parse("{}"))
end

private def wire_ids_call(call : Crig::Completion::CallId) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant,
    [Crig::Completion::AssistantContent.new(
      Crig::Completion::AssistantContent::Kind::ToolCall,
      tool_call: Crig::Completion::ToolCall.new(call, wire_ids_function),
    ).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
  )
end

private def wire_ids_result(call : Crig::Completion::CallId) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::User,
    [Crig::Completion::UserContent.new(
      Crig::Completion::UserContent::Kind::ToolResult,
      tool_result: Crig::Completion::ToolResult.new(call, "possibly_repaired", [Crig::Completion::ToolResultContent.text("")]),
    ).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
  )
end

describe Crig::Providers::Internal::WireIds do
  it "spells a rig-issued id as one alias no provider id takes" do
    issued = Crig::Completion::CallId.from_wire("")
    later = Crig::Completion::CallId.from_wire("")
    history = [
      wire_ids_call(Crig::Completion::CallId.from_wire("tool-0")),
      wire_ids_call(issued),
      wire_ids_result(issued),
      wire_ids_call(later),
    ]
    ids = Crig::Providers::Internal::WireIds.for_target(history, HistoryParity::Target.new, "model")

    ids.of(Crig::Completion::CallId.from_wire("tool-0")).should eq("tool-0")
    ids.of(issued).should eq("tool-1")
    ids.of(later).should eq("tool-2")
  end

  it "sends a provider's id as it stands, and a call outside the history as its own wire id" do
    provider = Crig::Completion::CallId.from_wire("real-1")
    ids = Crig::Providers::Internal::WireIds.for_target([wire_ids_result(provider)], HistoryParity::Target.new, "model")

    ids.of(provider).should eq("real-1")
    outside = Crig::Completion::CallId.from_wire("outside")
    ids.of(outside).should be_nil
    ids.spell(outside).should eq("outside")
  end
end
