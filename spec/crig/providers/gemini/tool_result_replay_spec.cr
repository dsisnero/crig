require "../../../support/gemini_native"
require "../../../spec_helper"

# The `functionResponse` part the native encoder writes for one tool result.
private def gemini_tool_response(
  content : Crig::Completion::ToolResultContent,
  provider : String? = nil,
  model : String = ::GeminiNative::MODEL,
) : JSON::Any
  result = Crig::Completion::ToolResult.new(Crig::Completion::CallId.from_wire(provider || ""), "test_tool", [content])
  message = Crig::Completion::Message.new(
    Crig::Completion::Message::Role::User, [Crig::Completion::UserContent.new(Crig::Completion::UserContent::Kind::ToolResult, tool_result: result).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
  )
  ::GeminiNative.content(message, model)["parts"][0]["functionResponse"]
end

private def gemini_tool_result_message(contents : Array(Crig::Completion::ToolResultContent))
  Crig::Completion::Message.from(
    Crig::Completion::UserContent.new(
      Crig::Completion::UserContent::Kind::ToolResult,
      tool_result: Crig::Completion::ToolResult.new(Crig::Completion::CallId.from_wire("mixed-call"), "mixed_tool", contents),
    )
  )
end

private def gemini_inline_images(response : JSON::Any) : Array(JSON::Any)
  response["parts"].as_a.compact_map { |part| part["inlineData"]? }
end

describe "Gemini tool-result replay" do
  it "keeps literal text and structured JSON results distinct" do
    literal = gemini_tool_response(Crig::Completion::ToolResultContent.text(%({"status":"ok"})))
    structured = gemini_tool_response(Crig::Completion::ToolResultContent.json(JSON.parse(%({"status":"ok"}))))

    literal["name"].as_s.should eq("test_tool")
    literal["response"]["result"].as_s.should eq(%({"status":"ok"}))
    structured["response"]["result"]["status"].as_s.should eq("ok")
  end

  it "replays provider-issued tool-result IDs on the wire" do
    response = gemini_tool_response(
      Crig::Completion::ToolResultContent.text("out"),
      "gemini-issued-id",
    )

    response["id"].as_s.should eq("gemini-issued-id")
  end

  it "does not send a minted local handle as a Gemini response ID" do
    response = gemini_tool_response(Crig::Completion::ToolResultContent.text("out"))

    response["id"].as_s.should eq("tool-0")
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

    response = ::GeminiNative.content(message)["parts"][0]["functionResponse"]
    response["response"]["result"]["literal"]["$ref"].as_s.should eq("tool_result_image_0")
    images = gemini_inline_images(response)
    images.size.should eq(1)
    images.first["displayName"]?.should be_nil
  end
end

describe "Gemini exact native tool-result originals" do
  it "omits local IDs on Gemini 2 and preserves ordered image parts beside text and JSON" do
    call = Crig::Completion::ToolCall.from_wire("", Crig::Completion::ToolFunction.new("lookup", JSON.parse("{}")))
    response = call.result([Crig::Completion::ToolResultContent.text("out")])
    message = Crig::Completion::Message.from(response)
    GeminiNative.content(message, "gemini-2.5-flash")["parts"][0]["functionResponse"]["id"]?.should be_nil
    cases = [
      [Crig::Completion::ToolResultContent.image_base64("first-image", Crig::Completion::ImageMediaType::PNG), Crig::Completion::ToolResultContent.text("between-images"), Crig::Completion::ToolResultContent.image_base64("second-image", Crig::Completion::ImageMediaType::JPEG)],
      [Crig::Completion::ToolResultContent.json(JSON.parse(%({"status":"ok"}))), Crig::Completion::ToolResultContent.image_base64("image-data", Crig::Completion::ImageMediaType::PNG)],
    ]
    cases.each_with_index do |parts, index|
      result = GeminiNative.content(gemini_tool_result_message(parts), "gemini-2.5-flash")["parts"][0]["functionResponse"]
      images = gemini_inline_images(result)
      if index == 0
        result["response"].should eq(JSON.parse(%({"result":"between-images"})))
        images.map(&.["data"].as_s).should eq(["first-image", "second-image"])
        images.map(&.["mimeType"].as_s).should eq(["image/png", "image/jpeg"])
      else
        result["response"].should eq(JSON.parse(%({"result":{"status":"ok"}})))
        images.map(&.["data"].as_s).should eq(["image-data"])
      end
      images.each { |part| part["displayName"]?.should be_nil }
    end
  end
end
