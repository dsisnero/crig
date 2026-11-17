require "../../../spec_helper"

# Ported from `providers/openai/completion/image_tool_result_gate_tests.rs`
# (upstream #2613). A provider that cannot carry an image in a tool result
# refuses locally; one that can sends it as an `image_url` part and forces
# array content.
private def image_tool_result_content : Array(Crig::Completion::ToolResultContent)
  [Crig::Completion::ToolResultContent.image_base64("iVBORw0KGgo=", Crig::Completion::ImageMediaType::PNG, nil)]
end

private def text_tool_result_content : Array(Crig::Completion::ToolResultContent)
  [Crig::Completion::ToolResultContent.text("ok")]
end

private def build_tool_result_messages(
  supports_image_tool_results : Bool,
  content : Array(Crig::Completion::ToolResultContent),
  array_content : Bool = false,
)
  message = Crig::Completion::Message.new(
    Crig::Completion::Message::Role::User,
    [Crig::Completion::UserContent.new(
      Crig::Completion::UserContent::Kind::ToolResult,
      tool_result: Crig::Completion::ToolResult.new("call_1", "view_file", content),
    )] of (Crig::Completion::UserContent | Crig::Completion::AssistantContent),
  )
  Crig::Providers::OpenAI::Chat::Message.from_core_message(
    message,
    array_content,
    supports_image_tool_results,
  )
end

describe "OpenAI Chat image tool-result gate (v0.43)" do
  it "refuses an image tool result when the provider cannot carry it" do
    error = expect_raises(Crig::EncodeError) do
      build_tool_result_messages(false, image_tool_result_content)
    end
    error.message.to_s.should contain("does not accept an image in a tool result")
    error.message.to_s.should contain("Responses API")
  end

  it "sends an image tool result when the provider supports it" do
    messages = build_tool_result_messages(true, image_tool_result_content)
    content = messages.first.tool_result_content.not_nil!.to_json_value
    content[0]["type"].as_s.should eq("image_url")
    content[0]["image_url"]["url"].as_s.should start_with("data:image/png;base64,")
  end

  it "forces array content for an image even when flattening is configured" do
    messages = build_tool_result_messages(true, image_tool_result_content, array_content: false)
    messages.first.tool_result_content.not_nil!.to_json_value.as_a?.should_not be_nil
  end

  it "leaves a text tool result untouched by the gate" do
    [false, true].each do |supports|
      messages = build_tool_result_messages(supports, text_tool_result_content)
      messages.first.tool_result_content.not_nil!.to_json_value.as_s.should eq("ok")
    end
  end

  it "refuses a mixed text and image result as a whole" do
    error = expect_raises(Crig::EncodeError) do
      build_tool_result_messages(false, [
        Crig::Completion::ToolResultContent.text("here is the file"),
        Crig::Completion::ToolResultContent.image_base64(
          "iVBORw0KGgo=",
          Crig::Completion::ImageMediaType::PNG,
          nil,
        ),
      ])
    end

    error.message.to_s.should contain("does not accept an image")
  end

  it "round-trips an image part through the wire shape" do
    message = Crig::Providers::OpenAI::Chat::Message.from_json_value(JSON.parse(
      %({"role":"tool","tool_call_id":"c1",) +
      %("content":[{"type":"image_url","image_url":{"url":"data:image/png;base64,AAAA"}}]})
    ))

    content = message.tool_result_content.not_nil!
    content.has_image?.should be_true
    content.to_json_value.as_a[0]["type"].as_s.should eq("image_url")
  end
end
