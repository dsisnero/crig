require "../../../support/gemini_native"
require "../../../spec_helper"

private def gemini_tool_response(
  content : Crig::Completion::ToolResultContent,
  provider : Crig::Completion::ProviderCallId? = nil,
) : Crig::Providers::Gemini::FunctionResponse
  result = Crig::Completion::ToolResult.new(provider.try(&.call_id) || "", "test_tool", [content], local: provider.nil?)
  message = Crig::Completion::Message.new(
    Crig::Completion::Message::Role::User,
    Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
      Crig::Completion::UserContent.new(Crig::Completion::UserContent::Kind::ToolResult, tool_result: result)
    ),
  )
  ::GeminiNative.content(message).parts.first.part.function_response.not_nil!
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

    JSON.parse(response.to_json)["id"].as_s.should eq("tool-0")
  end

  it "refuses unsupported tool-result formats during native preparation" do
    target = GeminiNative.wire.replay_target
    [Crig::Completion::ImageMediaType::GIF, Crig::Completion::ImageMediaType::HEIC, Crig::Completion::ImageMediaType::HEIF, Crig::Completion::ImageMediaType::SVG].each do |media_type|
      image = Crig::Completion::Image.base64("image-data", media_type)
      target.encodes(target.model, Crig::Completion::History::Media.new(image, Crig::Completion::History::Place::ToolResult)).should be_false
    end
  end

  it "sends URL images alongside the independent response value" do
    message = gemini_tool_result_message([Crig::Completion::ToolResultContent.image_url("https://example.com/image.png", Crig::Completion::ImageMediaType::PNG), Crig::Completion::ToolResultContent.text("after-image")])
    encoded = GeminiNative.wire.encode(Crig::Completion::Request::CompletionRequest.new(chat_history: [message]), Crig::Wire::Mode::Unary)
    response = JSON.parse(String.new(encoded.body.bytes.not_nil!))["contents"][0]["parts"][0]["functionResponse"]
    response["response"]["result"].as_s.should eq("after-image")
    response["parts"][0]["fileData"]["fileUri"].as_s.should eq("https://example.com/image.png")
  end

  it "preserves literal JSON refs beside unreferenced inline image parts" do
    message = gemini_tool_result_message([
      Crig::Completion::ToolResultContent.json(JSON.parse(%({"literal":{"$ref":"tool_result_image_0"}}))),
      Crig::Completion::ToolResultContent.image_base64("image-data", Crig::Completion::ImageMediaType::PNG),
    ])

    response = ::GeminiNative.content(message).parts.first.part.function_response.not_nil!
    response.response.not_nil!["result"]["literal"]["$ref"].as_s.should eq("tool_result_image_0")
    response.parts.not_nil!.first.inline_data.not_nil!.display_name.should be_nil
  end
end

describe "Gemini exact native tool-result originals" do
  it "omits local IDs on Gemini 2 and preserves ordered image parts beside text and JSON" do
    call = Crig::Completion::ToolCall.new("", Crig::Completion::ToolFunction.new("lookup", JSON.parse("{}")))
    response = call.result([Crig::Completion::ToolResultContent.text("out")])
    message = Crig::Completion::Message.from(response)
    GeminiNative.content(message, "gemini-2.5-flash").parts.first.part.function_response.not_nil!.id.should be_nil
    cases = [
      [Crig::Completion::ToolResultContent.image_base64("first-image", Crig::Completion::ImageMediaType::PNG), Crig::Completion::ToolResultContent.text("between-images"), Crig::Completion::ToolResultContent.image_base64("second-image", Crig::Completion::ImageMediaType::JPEG)],
      [Crig::Completion::ToolResultContent.json(JSON.parse(%({"status":"ok"}))), Crig::Completion::ToolResultContent.image_base64("image-data", Crig::Completion::ImageMediaType::PNG)],
    ]
    cases.each_with_index do |parts, index|
      result = GeminiNative.content(gemini_tool_result_message(parts), "gemini-2.5-flash").parts.first.part.function_response.not_nil!
      if index == 0
        result.response.should eq(JSON.parse(%({"result":"between-images"})))
        result.parts.not_nil!.map(&.inline_data.not_nil!.data).should eq(["first-image", "second-image"])
        result.parts.not_nil!.map(&.inline_data.not_nil!.mime_type).should eq(["image/png", "image/jpeg"])
      else
        result.response.should eq(JSON.parse(%({"result":{"status":"ok"}})))
        result.parts.not_nil!.map(&.inline_data.not_nil!.data).should eq(["image-data"])
      end
      result.parts.not_nil!.each { |part| part.inline_data.not_nil!.display_name.should be_nil }
    end
  end
end
