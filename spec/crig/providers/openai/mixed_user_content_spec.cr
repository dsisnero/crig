require "../../../spec_helper"

describe "OpenAI Chat mixed user content replay" do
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

    replay = Crig::Providers::OpenAI::Chat::Message.from_core_message(message)

    replay.map(&.kind).should eq([
      Crig::Providers::OpenAI::Chat::Message::Kind::User,
      Crig::Providers::OpenAI::Chat::Message::Kind::ToolResult,
      Crig::Providers::OpenAI::Chat::Message::Kind::User,
    ])
    replay[0].user_content.not_nil!.first.text.should eq("before")
    replay[1].tool_call_id.should eq("call-id")
    replay[1].tool_result_content.not_nil!.as_text.should eq("tool output")
    replay[2].user_content.not_nil!.first.text.should eq("after")
  end

  it "preserves individual text and JSON blocks for array-format tool results" do
    result = Crig::Completion::ToolResult.new(
      "call-id",
      "tool",
      [
        Crig::Completion::ToolResultContent.text("first"),
        Crig::Completion::ToolResultContent.json(JSON.parse(%({"status":"ok"}))),
        Crig::Completion::ToolResultContent.text("second"),
      ],
    )
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
        Crig::Completion::UserContent.new(Crig::Completion::UserContent::Kind::ToolResult, tool_result: result)
      ),
    )

    content = Crig::Providers::OpenAI::Chat::Message
      .from_core_message(message, tool_result_array_content: true)
      .first.tool_result_content.not_nil!

    content.kind.array?.should be_true
    content.array_value.not_nil!.map(&.text).should eq(["first", %({"status":"ok"}), "second"])
  end

  it "replays minted tool IDs as a self-consistent assistant/result pair" do
    assistant = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.tool_call("tool-0", "get_weather", JSON.parse(%({"city":"Tokyo"})))
      ),
    )
    result = Crig::Completion::Message.tool_result("tool-0", "22C")

    assistant_id = Crig::Providers::OpenAI::Chat::Message
      .from_core_message(assistant)
      .first.tool_calls.first.id
    result_id = Crig::Providers::OpenAI::Chat::Message
      .from_core_message(result)
      .first.tool_call_id

    assistant_id.should eq("tool-0")
    result_id.should eq(assistant_id)
  end
end
