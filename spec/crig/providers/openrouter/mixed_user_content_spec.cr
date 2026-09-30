require "../../../spec_helper"

describe "OpenRouter mixed user content replay" do
  it "preserves order around tool results and uses the provider call ID" do
    content = [
      Crig::Completion::UserContent.text("before"),
      Crig::Completion::UserContent.tool_result_with_call_id("result-id", "call-id", "tool output"),
      Crig::Completion::UserContent.text("after"),
    ] of (Crig::Completion::UserContent | Crig::Completion::AssistantContent)
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many(content),
    )

    replay = Crig::Providers::OpenRouter::Message.from_core_message(message)

    replay.map(&.kind).should eq([
      Crig::Providers::OpenRouter::Message::Kind::User,
      Crig::Providers::OpenRouter::Message::Kind::ToolResult,
      Crig::Providers::OpenRouter::Message::Kind::User,
    ])
    replay[0].user_content.not_nil!.first.text.should eq("before")
    replay[1].tool_call_id.should eq("call-id")
    replay[1].tool_result_content.should eq("tool output")
    replay[2].user_content.not_nil!.first.text.should eq("after")
  end
end
