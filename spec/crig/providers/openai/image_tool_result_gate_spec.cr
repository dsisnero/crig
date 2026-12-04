require "../../../spec_helper"

# Ported from `providers/openai/completion/image_tool_result_gate_tests.rs`
# (upstream #2613). A provider that cannot carry an image in a tool result states
# it there and sends the image beside it; one that can carries the image in the
# tool result itself.
private def image_tool_result_content : Array(Crig::Completion::ToolResultContent)
  [Crig::Completion::ToolResultContent.image_base64("iVBORw0KGgo=", Crig::Completion::ImageMediaType::PNG, nil)]
end

private def text_tool_result_content : Array(Crig::Completion::ToolResultContent)
  [Crig::Completion::ToolResultContent.text("ok")]
end

private def image_gate_body(
  supports_image_tool_results : Bool,
  content : Array(Crig::Completion::ToolResultContent),
) : Array(JSON::Any)
  assistant = Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant,
    [Crig::Completion::AssistantContent.tool_call("call_1", "view_file", JSON.parse("{}"))
      .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
  )
  message = Crig::Completion::Message.new(
    Crig::Completion::Message::Role::User,
    [Crig::Completion::UserContent.new(
      Crig::Completion::UserContent::Kind::ToolResult,
      tool_result: Crig::Completion::ToolResult.new(Crig::Completion::CallId.from_wire("call_1"), "view_file", content),
    )] of (Crig::Completion::UserContent | Crig::Completion::AssistantContent),
  )
  request = Crig::Completion::Request::CompletionRequest.new(
    chat_history: [assistant, message],
    tools: [Crig::Completion::ToolDefinition.new("view_file", "view a file", JSON.parse(%({"type":"object"})))],
  )
  quirks = Crig::Providers::OpenAI::Wire::Chat::Quirks.new(supports_image_tool_results: supports_image_tool_results)
  openai_chat_body("gpt-4o-mini", request, quirks: quirks)["messages"].as_a
end

describe "OpenAI Chat image tool-result gate (v0.43)" do
  it "states an unsupported image in the tool result and sends the image beside it" do
    messages = image_gate_body(false, image_tool_result_content)

    tool = messages.find { |message| message["role"] == "tool" }.not_nil!
    tool["content"].as_s.should eq("(see attached image)")

    attached = messages.last
    attached["role"].as_s.should eq("user")
    attached["content"].as_a.last["image_url"]["url"].as_s.should start_with("data:image/png;base64,")
  end

  it "carries a supported image in the tool result itself, as array content" do
    messages = image_gate_body(true, image_tool_result_content)

    tool = messages.find { |message| message["role"] == "tool" }.not_nil!
    content = tool["content"].as_a
    content[0]["type"].as_s.should eq("image_url")
    content[0]["image_url"]["url"].as_s.should start_with("data:image/png;base64,")
  end

  it "leaves a text tool result untouched by the gate" do
    [false, true].each do |supports|
      tool = image_gate_body(supports, text_tool_result_content).find { |message| message["role"] == "tool" }.not_nil!
      tool["content"].as_s.should eq("ok")
    end
  end

  it "states a mixed text and image result's image apart from its text" do
    messages = image_gate_body(false, [
      Crig::Completion::ToolResultContent.text("here is the file"),
      Crig::Completion::ToolResultContent.image_base64(
        "iVBORw0KGgo=",
        Crig::Completion::ImageMediaType::PNG,
        nil,
      ),
    ])

    tool = messages.find { |message| message["role"] == "tool" }.not_nil!
    tool["content"].as_s.should contain("here is the file")
    tool["content"].as_s.should contain("see attached image")
  end
end
