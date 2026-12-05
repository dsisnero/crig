require "../../../spec_helper"

# The pinned history adapter places a user turn's tool results before its text,
# and a result answering a known call becomes the wire's `tool` message.
describe "OpenAI Chat mixed user content replay" do
  it "keeps a result message the wire's `tool` role, in place" do
    assistant = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      [Crig::Completion::AssistantContent.tool_call("call-id", "tool", JSON.parse("{}"))
        .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
    )
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      [Crig.spec_tool_result("call-id", "tool output")
        .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
    )
    after = Crig::Completion::Message.user("after")

    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [assistant, message, after],
      tools: [Crig::Completion::ToolDefinition.new("tool", "tool", JSON.parse(%({"type":"object"})))],
    )
    replay = openai_chat_body("gpt-4o-mini", request)["messages"].as_a

    replay.map { |entry| entry["role"].as_s }.should eq(["assistant", "tool", "user"])
    replay[1]["tool_call_id"].as_s.should eq("call-id")
    replay[1]["content"].as_s.should eq("tool output")
    replay[2]["content"].as_s.should eq("after")
  end

  it "joins a result's parts into one string on a string-format wire" do
    # `request_tests.rs::a_result_is_a_string_or_its_parts`: without array
    # content, the parts are one string joined by a newline.
    result = Crig::Completion::ToolResult.new(
      Crig::Completion::CallId.from_wire("call-id"),
      "tool",
      [
        Crig::Completion::ToolResultContent.text("first"),
        Crig::Completion::ToolResultContent.json(JSON.parse(%({"status":"ok"}))),
      ] of Crig::Completion::ToolResultContent,
    )
    assistant = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      [Crig::Completion::AssistantContent.tool_call("call-id", "tool", JSON.parse("{}"))
        .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
    )
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      [Crig::Completion::UserContent.new(Crig::Completion::UserContent::Kind::ToolResult, tool_result: result)
        .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
    )

    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [assistant, message],
      tools: [Crig::Completion::ToolDefinition.new("tool", "tool", JSON.parse(%({"type":"object"})))],
    )
    sent = openai_chat_body("gpt-4o-mini", request)
    sent["messages"][1]["content"].should eq(%(first\n{"status":"ok"}))
  end

  it "preserves individual text and JSON blocks for array-format tool results" do
    result = Crig::Completion::ToolResult.new(
      Crig::Completion::CallId.from_wire("call-id"),
      "tool",
      [
        Crig::Completion::ToolResultContent.text("first"),
        Crig::Completion::ToolResultContent.json(JSON.parse(%({"status":"ok"}))),
        Crig::Completion::ToolResultContent.text("second"),
      ] of Crig::Completion::ToolResultContent,
    )
    assistant = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      [Crig::Completion::AssistantContent.tool_call("call-id", "tool", JSON.parse("{}"))
        .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
    )
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      [Crig::Completion::UserContent.new(Crig::Completion::UserContent::Kind::ToolResult, tool_result: result)
        .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
    )

    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [assistant, message],
      tools: [Crig::Completion::ToolDefinition.new("tool", "tool", JSON.parse(%({"type":"object"})))],
    )
    wire = chat_wire_config(provider: "openai").chat("gpt-4o-mini").with_tool_result_array_content
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    messages = JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes.not_nil!))["messages"].as_a
    content = messages[1]["content"]

    content.as_a.map { |part| part["text"].as_s }.should eq(["first", %({"status":"ok"}), "second"])
  end

  it "replays minted tool IDs as a self-consistent assistant/result pair" do
    assistant = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      [Crig::Completion::AssistantContent.tool_call("tool-0", "get_weather", JSON.parse(%({"city":"Tokyo"})))
        .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
    )
    result = Crig::Completion::Message.tool_result(Crig::Completion::CallId.from_wire("tool-0"), "get_weather", "22C")

    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [assistant, result],
      tools: [Crig::Completion::ToolDefinition.new("get_weather", "weather", JSON.parse(%({"type":"object"})))],
    )
    messages = openai_chat_body("gpt-4o-mini", request)["messages"].as_a
    assistant_id = messages[0]["tool_calls"].as_a.first["id"].as_s
    result_id = messages[1]["tool_call_id"].as_s

    assistant_id.should eq("tool-0")
    result_id.should eq(assistant_id)
  end
end
