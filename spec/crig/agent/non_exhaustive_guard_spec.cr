require "../../spec_helper"

# Upstream marks these agent types `#[non_exhaustive]` (v0.44 #2735). Crystal
# cannot hold the attribute; its exhaustive `case … in` over each enum is the
# guard instead — a new member fails to compile at every consumer. What the
# compiler cannot state is the *set* the port means to carry, so this spec walks
# each one: adding a member fails here until the port decides its spelling and
# its consumers.
describe "the agent non-exhaustive guard (v0.44 #2735)" do
  it "walks every streamed-run item the port can report" do
    members = Crig::MultiTurnStreamItem::Kind.values.map(&.to_s).sort
    members.should eq([
      "CompletionCall",
      "FinalResponse",
      "ModelTurnRetried",
      "StreamAssistantItem",
      "ToolCall",
      "ToolExecutionCommitted",
      "ToolResult",
    ])

    # Each member's wire tag (`rename_all = "camelCase"`), and the payload it
    # cannot be built without.
    spellings = {
      "StreamAssistantItem"    => "streamAssistantItem",
      "ToolCall"               => "toolCall",
      "ToolExecutionCommitted" => "toolExecutionCommitted",
      "ToolResult"             => "toolResult",
      "CompletionCall"         => "completionCall",
      "ModelTurnRetried"       => "modelTurnRetried",
      "FinalResponse"          => "finalResponse",
    }
    spellings.each { |member, tag| tag.should eq(member[0].downcase + member[1..]) }
  end

  it "walks every action an invalid tool call can take" do
    members = Crig::InvalidToolCallAction::Kind.values.map(&.to_s).sort
    members.should eq(["Fail", "Repair", "Retry", "Skip", "Stop"])

    # Every action is constructible through its own door, which is what a
    # consumer matches on.
    [
      Crig::InvalidToolCallAction.fail,
      Crig::InvalidToolCallAction.retry("try again"),
      Crig::InvalidToolCallAction.repair("add"),
      Crig::InvalidToolCallAction.skip("skipped"),
      Crig::InvalidToolCallAction.stop("terminated"),
    ].map { |action| action.kind.to_s }.sort.should eq(members)
  end

  it "walks every failure a prompt can report" do
    members = Crig::Completion::PromptError::Kind.values.map(&.to_s).sort
    members.should eq([
      "CompletionError",
      "MaxTurnsError",
      "MemoryError",
      "Other",
      "PromptCancelled",
      "Report",
      "ToolError",
      "ToolServerError",
      "UnknownToolCall",
    ])
  end

  it "has no StreamedTurnEvent counterpart to walk" do
    # Upstream's `StreamedTurnEvent` is the streamed driver's own enum. The port's
    # streamed driver reports through the `StreamItem` vocabulary
    # (`Crig::StreamTextDelta` and siblings) instead, so there is no enum member
    # set to walk; introducing one means deciding its consumers here first.
    Crig::StreamTextDelta.new("a").delta.should eq("a")
    Crig::StreamModelTurnRetried.new(1).turn.should eq(1)
    Crig::StreamToolCalls.new([] of Crig::Completion::ToolCall).calls.should be_empty
  end
end
