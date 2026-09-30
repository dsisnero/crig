require "../../../spec_helper"

private def gemini_tool_response(
  content : Crig::Completion::ToolResultContent,
  provider : Crig::Completion::ProviderCallId? = nil,
) : Crig::Providers::Gemini::FunctionResponse
  result = Crig::Completion::ToolResult.new("minted-id", "test_tool", [content], provider)
  message = Crig::Completion::Message.new(
    Crig::Completion::Message::Role::User,
    Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
      Crig::Completion::UserContent.new(Crig::Completion::UserContent::Kind::ToolResult, tool_result: result)
    ),
  )
  Crig::Providers::Gemini::Content.from_message(message).parts.first.part.function_response.not_nil!
end

private def gemini_tool_result_message(contents : Array(Crig::Completion::ToolResultContent))
  Crig::Completion::Message.from(
    Crig::Completion::UserContent.new(
      Crig::Completion::UserContent::Kind::ToolResult,
      tool_result: Crig::Completion::ToolResult.new("mixed-call", "mixed_tool", contents),
    )
  )
end

describe "Gemini tool-result replay" do
  it "keeps literal text and structured JSON results distinct" do
    literal = gemini_tool_response(Crig::Completion::ToolResultContent.text(%({"status":"ok"})))
    structured = gemini_tool_response(Crig::Completion::ToolResultContent.json(JSON.parse(%({"status":"ok"}))))

    literal.name.should eq("test_tool")
    literal.response.not_nil!["result"].as_s.should eq(%({"status":"ok"}))
    structured.response.not_nil!["result"]["status"].as_s.should eq("ok")
  end

  it "replays provider-issued tool-result IDs on the wire" do
    response = gemini_tool_response(
      Crig::Completion::ToolResultContent.text("out"),
      Crig::Completion::ProviderCallId.new("gemini-issued-id"),
    )

    JSON.parse(response.to_json)["id"].as_s.should eq("gemini-issued-id")
  end

  it "does not send a minted local handle as a Gemini response ID" do
    response = gemini_tool_response(Crig::Completion::ToolResultContent.text("out"))

    JSON.parse(response.to_json)["id"]?.should be_nil
  end

  it "rejects unsupported tool-result image media types" do
    [
      Crig::Completion::ImageMediaType::GIF,
      Crig::Completion::ImageMediaType::HEIC,
      Crig::Completion::ImageMediaType::HEIF,
      Crig::Completion::ImageMediaType::SVG,
    ].each do |media_type|
      message = Crig::Completion::Message.from(
        Crig::Completion::UserContent.new(
          Crig::Completion::UserContent::Kind::ToolResult,
          tool_result: Crig::Completion::ToolResult.new(
            "image_tool",
            Crig::OneOrMany(Crig::Completion::ToolResultContent).one(
              Crig::Completion::ToolResultContent.image_base64("image-data", media_type)
            )
          ),
        )
      )

      expect_raises(Crig::Completion::MessageError, /supported types are JPEG, PNG, and WEBP/) do
        Crig::Providers::Gemini::Content.from_message(message)
      end
    end
  end

  it "rejects a URL image even when a tool result also has a response value" do
    message = gemini_tool_result_message([
      Crig::Completion::ToolResultContent.image_url(
        "https://example.com/image.png",
        Crig::Completion::ImageMediaType::PNG,
      ),
      Crig::Completion::ToolResultContent.text("after-image"),
    ])

    expect_raises(Crig::Completion::MessageError, /URL-backed images are not supported/) do
      Crig::Providers::Gemini::Content.from_message(message)
    end
  end

  it "preserves literal JSON refs beside unreferenced inline image parts" do
    message = gemini_tool_result_message([
      Crig::Completion::ToolResultContent.json(JSON.parse(%({"literal":{"$ref":"tool_result_image_0"}}))),
      Crig::Completion::ToolResultContent.image_base64("image-data", Crig::Completion::ImageMediaType::PNG),
    ])

    response = Crig::Providers::Gemini::Content.from_message(message).parts.first.part.function_response.not_nil!
    response.response.not_nil!["result"]["literal"]["$ref"].as_s.should eq("tool_result_image_0")
    response.parts.not_nil!.first.inline_data.not_nil!.display_name.should be_nil
  end
end
