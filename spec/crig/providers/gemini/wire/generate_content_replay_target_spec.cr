require "../../../../spec_helper"

private alias GTC = Crig::Completion
private alias GTH = Crig::Completion::History

private def gt_wire(model = "gemini-3-flash-preview")
  Crig::Providers::Gemini::GeminiConfig.new("k").completion(model)
end

private def gt_body(wire, history, tools = [] of GTC::ToolDefinition)
  request = GTC::Request::CompletionRequest.new(chat_history: history, tools: tools)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

describe "GenerateContent native target policy" do
  it "recognizes versioned, live, prefixed and alias models for call IDs" do
    target = gt_wire.replay_target
    {"gemini-2.5-flash" => false, "gemini-2.0-flash" => false, "gemini-3-flash-preview" => true, "gemini-3.8-flash" => true, "gemini-live-3-flash" => true, "models/GEMINI-3-pro" => true, "gemini-flash-latest" => true, "claude-sonnet-4-5" => true, "gpt-oss-120b" => true, "gemma-3-27b-it" => false}.each do |model, takes|
      id = "call." + "y" * 80 + "|x"
      normalized = target.normalize_tool_call_id(id, model, nil)
      normalized.should eq(takes ? "call_" + "y" * 59 : id)
    end
    target.accepts("gemini-2.5-flash").tool_result_images?.should be_false
    %w[gemini-3.8-flash gemini-flash-latest claude-sonnet-4-5].each do |model|
      target.accepts(model).tool_result_images?.should be_true
    end
  end

  it "admits only supported media forms and image formats by role" do
    target = gt_wire.replay_target
    GTC::ImageMediaType.values.each do |type|
      image = GTC::Image.base64("aW1hZ2U=", type)
      target.encodes(target.model, GTH::Media.new(image, GTH::Place::User)).should eq({GTC::ImageMediaType::JPEG, GTC::ImageMediaType::PNG, GTC::ImageMediaType::WEBP, GTC::ImageMediaType::HEIC, GTC::ImageMediaType::HEIF}.includes?(type))
      target.encodes(target.model, GTH::Media.new(image, GTH::Place::ToolResult)).should eq({GTC::ImageMediaType::JPEG, GTC::ImageMediaType::PNG, GTC::ImageMediaType::WEBP}.includes?(type))
    end
    target.encodes(target.model, GTH::Media.new(GTC::Image.url("https://image", GTC::ImageMediaType::PNG), GTH::Place::ToolResult)).should be_false
    target.encodes(target.model, GTH::Media.new(GTC::Image.new(GTC::DocumentSourceKind.file_id("file"), GTC::ImageMediaType::PNG), GTH::Place::User)).should be_false
    target.encodes(target.model, GTH::Media.new(GTC::Audio.string("audio", GTC::AudioMediaType::MP3))).should be_false
    target.encodes(target.model, GTH::Media.new(GTC::Audio.url("https://audio", GTC::AudioMediaType::MP3))).should be_true
    target.encodes(target.model, GTH::Media.new(GTC::Video.url("https://www.youtube.com/watch?v=x"))).should be_true
    target.encodes(target.model, GTH::Media.new(GTC::Video.url("https://other"))).should be_false
    target.encodes(target.model, GTH::Media.new(GTC::Document.base64("dGV4dA==", GTC::DocumentMediaType::TXT))).should be_false
    target.encodes(target.model, GTH::Media.new(GTC::Document.base64("cGRm", GTC::DocumentMediaType::PDF))).should be_true
  end

  it "relocates result images for Gemini 2 and retains inline parts for Gemini 3" do
    %w[gemini-2.5-flash gemini-3-flash-preview].each do |model|
      wire = gt_wire(model)
      block = GTC::AssistantContent.tool_call("c1", "f", JSON.parse("{}"))
      call = block.tool_call || raise "call"
      parts = [GTC::ToolResultContent.text("before"), GTC::ToolResultContent.image_base64("aW1hZ2U=", GTC::ImageMediaType::PNG), GTC::ToolResultContent.json(JSON.parse(%({"literal":{"$ref":"tool_result_image_0"}})))]
      result = GTC::UserContent.new(GTC::UserContent::Kind::ToolResult, tool_result: call.result(parts))
      tools = [GTC::ToolDefinition.new("f", "f", JSON.parse(%({"type":"object"})))]
      body = gt_body(wire, [GTC::Message.user("q"), GTC::Message.assistant(GTC::AssistantMessage.new([block])), GTC::Message.user([result, GTC::UserContent.text("after")])], tools)
      contents = body["contents"].as_a
      response = contents[2]["parts"][0]["functionResponse"]
      if model.starts_with?("gemini-3")
        response["parts"][0]["inlineData"]["data"].as_s.should eq("aW1hZ2U=")
        response["response"]["result"][1]["literal"]["$ref"].as_s.should eq("tool_result_image_0")
      else
        response["parts"]?.should be_nil
        contents.last["parts"].as_a.any? { |part| part["inlineData"]? }.should be_true
      end
      contents[2]["parts"].as_a.all? { |part| part["functionResponse"]? }.should be_true
      contents[3]["parts"][0]["text"].as_s.should eq("after")
    end
  end

  it "encodes assistant images, documents, audio and video after shared adaptation" do
    wire = gt_wire
    image = GTC::Image.raw(Bytes[0x89, 0x50, 0x4e, 0x47], GTC::ImageMediaType::PNG)
    user = [GTC::UserContent.new(GTC::UserContent::Kind::Document, document: GTC::Document.string("context", GTC::DocumentMediaType::TXT)), GTC::UserContent.new(GTC::UserContent::Kind::Document, document: GTC::Document.url("gs://bucket/a.pdf", GTC::DocumentMediaType::PDF)), GTC::UserContent.new(GTC::UserContent::Kind::Audio, audio: GTC::Audio.raw(Bytes[1, 2], GTC::AudioMediaType::MP3)), GTC::UserContent.new(GTC::UserContent::Kind::Video, video: GTC::Video.url("https://www.youtube.com/watch?v=x", additional_params: JSON.parse(%({"videoMetadata":{"startOffset":"1s"}}))))]
    body = gt_body(wire, [GTC::Message.user(user), GTC::Message.assistant(GTC::AssistantMessage.new([GTC::AssistantContent.new(GTC::AssistantContent::Kind::Image, image: image)]))])
    parts = body["contents"][0]["parts"]
    parts[0]["text"].as_s.should eq("context")
    parts[1]["fileData"]["fileUri"].as_s.should eq("gs://bucket/a.pdf")
    parts[2]["inlineData"]["data"].as_s.should eq("AQI=")
    parts[3]["videoMetadata"]["startOffset"].as_s.should eq("1s")
    body["contents"][1]["parts"][0]["inlineData"]["data"].as_s.should eq("iVBORw==")
  end
end
