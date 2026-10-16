require "../../../spec_helper"

# Ported from `providers/internal/wire_ids/tests.rs` (upstream #2613, #2617):
# how a request spells its tool calls' ids on a wire that requires one. A
# provider's id is sent as it is; an id rig issued is spelled as a
# request-local alias `tool-<n>` that no provider id takes, shared by a call
# and its result.
private def wire_ids_function : Crig::Completion::ToolFunction
  Crig::Completion::ToolFunction.new("test", JSON.parse("{}"))
end

private def wire_ids_call(id : String, provider : String? = nil) : Crig::Completion::Message
  call = Crig::Completion::ToolCall.new(
    id,
    wire_ids_function,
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

private def wire_ids_result(id : String, provider : String? = nil) : Crig::Completion::Message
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

describe Crig::Providers::Internal::WireIds do
  it "assigns one message's slots atomically, in source content order" do
    first = Crig::Completion::AssistantContent.new(
      Crig::Completion::AssistantContent::Kind::ToolCall,
      tool_call: Crig::Completion::ToolCall.new(
        "first",
        wire_ids_function,
        provider: Crig::Completion::ProviderCallId.new("first"),
      ),
    )
    second = Crig::Completion::AssistantContent.new(
      Crig::Completion::AssistantContent::Kind::ToolCall,
      tool_call: Crig::Completion::ToolCall.new(
        "second",
        wire_ids_function,
        provider: Crig::Completion::ProviderCallId.new("second"),
      ),
    )
    history = [
      Crig::Completion::Message.new(
        Crig::Completion::Message::Role::Assistant,
        [
          Crig::Completion::AssistantContent.text("before").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
          first.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
          Crig::Completion::AssistantContent.text("between").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
          second.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        ],
      ),
    ]
    ids = Crig::Providers::Internal::WireIds.new(history)

    [1, 3].each do |count|
      slots = Array.new(count) { "unchanged" }
      expect_raises(Crig::Providers::Internal::WireSlotCount) do
        ids.apply(0, slots)
      end
      slots.all? { |slot| slot == "unchanged" }.should be_true
    end

    slots = ["x", "y"]
    ids.apply(0, slots)
    slots.should eq(["first", "second"])
  end

  it "spells a rig-issued id as one alias no provider id takes" do
    issued = "local-issued"
    history = [
      wire_ids_call("tool-0", provider: "tool-0"),
      wire_ids_call(issued),
      wire_ids_result(issued),
      wire_ids_call("local-later"),
    ]
    ids = Crig::Providers::Internal::WireIds.new(history)

    ids.get(0, 0).should eq("tool-0")
    ids.get(1, 0).should eq("tool-1")
    ids.get(2, 0).should eq(ids.get(1, 0))
    ids.get(3, 0).should eq("tool-2")
  end

  it "keeps a provider result's id when its call is absent" do
    ids = Crig::Providers::Internal::WireIds.new([wire_ids_result("real-1", provider: "real")])

    ids.get(0, 0).should eq("real")
  end
end
