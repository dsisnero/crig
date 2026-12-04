require "../../../../spec_helper"

private alias AMC = Crig::Completion
private alias AMH = AMC::History
private alias AMW = Crig::Providers::Anthropic::Wire

describe "Messages media encoding contract" do
  it "states exactly the image forms carried in users and results" do
    target = Crig::Providers::Anthropic::AnthropicConfig.new("k").completion("claude-sonnet-4-6").replay_target
    ids = Crig::Providers::Internal::WireIds.for_target(([] of AMC::Message), target, target.model)
    [
      {AMC::DocumentSourceKind.base64("aGk="), AMC::ImageMediaType::PNG, true},
      {AMC::DocumentSourceKind.base64("aGk="), nil, false},
      {AMC::DocumentSourceKind.base64("aGk="), AMC::ImageMediaType::HEIC, false},
      {AMC::DocumentSourceKind.url("https://example.com/a.png"), nil, true},
      {AMC::DocumentSourceKind.file_id("file_image"), nil, true},
      {AMC::DocumentSourceKind.string("not an image"), nil, false},
    ].each do |source, type, carried|
      image = AMC::Image.new(source, type)
      result = AMC::ToolResult.new(Crig::Completion::CallId.from_wire("toolu_1"), "shot", [AMC::ToolResultContent.new(AMC::ToolResultContent::Kind::Image, image: image)])
      [
        {AMH::Place::User, AMC::UserContent.new(AMC::UserContent::Kind::Image, image: image)},
        {AMH::Place::ToolResult, AMC::UserContent.new(AMC::UserContent::Kind::ToolResult, tool_result: result)},
      ].each do |place, part|
        target.encodes(target.model, AMH::Media.new(image, place)).should eq(carried)
        if carried
          AMW::MessagesContent.user(part, ids).should_not be_nil
        else
          expect_raises(Crig::EncodeError) { AMW::MessagesContent.user(part, ids) }
        end
      end
      target.encodes(target.model, AMH::Media.new(image, AMH::Place::Assistant)).should be_false
    end
  end

  it "carries only decodable document sources and preserves metadata" do
    target = Crig::Providers::Anthropic::AnthropicConfig.new("k").completion("claude-sonnet-4-6").replay_target
    ids = Crig::Providers::Internal::WireIds.for_target(([] of AMC::Message), target, target.model)
    [
      {AMC::DocumentSourceKind.base64("JVBERi0="), AMC::DocumentMediaType::PDF, true},
      {AMC::DocumentSourceKind.url("https://example.com/a.pdf"), AMC::DocumentMediaType::PDF, true},
      {AMC::DocumentSourceKind.url("https://example.com/a.pdf"), nil, true},
      {AMC::DocumentSourceKind.url("https://example.com/a.txt"), AMC::DocumentMediaType::TXT, false},
      {AMC::DocumentSourceKind.file_id("file_doc"), nil, true},
      {AMC::DocumentSourceKind.string("plain"), AMC::DocumentMediaType::TXT, true},
      {AMC::DocumentSourceKind.string("plain"), nil, true},
      {AMC::DocumentSourceKind.base64("cGxhaW4="), AMC::DocumentMediaType::TXT, true},
      {AMC::DocumentSourceKind.base64("cmlnLG1hdHJpeAo="), AMC::DocumentMediaType::CSV, true},
      {AMC::DocumentSourceKind.string("<p>hi</p>"), AMC::DocumentMediaType::HTML, true},
      {AMC::DocumentSourceKind.base64("//79"), AMC::DocumentMediaType::CSV, false},
      {AMC::DocumentSourceKind.base64("cGxhaW4="), nil, false},
    ].each do |source, type, carried|
      document = AMC::Document.new(source, type, JSON.parse(%({"title":"title","context":"context","citations":{"enabled":true,"extra":1}})))
      target.encodes(target.model, AMH::Media.new(document)).should eq(carried)
      part = AMC::UserContent.new(AMC::UserContent::Kind::Document, document: document)
      if carried
        sent = AMW::MessagesContent.user(part, ids) || raise "document"
        sent["title"].as_s.should eq("title")
        sent["context"].as_s.should eq("context")
        sent["citations"].should eq(JSON.parse(%({"enabled":true})))
      else
        expect_raises(Crig::EncodeError) { AMW::MessagesContent.user(part, ids) }
      end
    end
  end

  it "refuses audio/video and malformed document citations" do
    target = Crig::Providers::Anthropic::AnthropicConfig.new("k").completion("claude-sonnet-4-6").replay_target
    audio = AMC::Audio.new(AMC::DocumentSourceKind.base64("SUQz"), AMC::AudioMediaType::MP3)
    video = AMC::Video.new(AMC::DocumentSourceKind.url("https://example.com/a.mp4"), AMC::VideoMediaType::MP4)
    target.encodes(target.model, AMH::Media.new(audio)).should be_false
    target.encodes(target.model, AMH::Media.new(video)).should be_false
    ids = Crig::Providers::Internal::WireIds.for_target(([] of AMC::Message), target, target.model)
    expect_raises(Crig::EncodeError) { AMW::MessagesContent.user(AMC::UserContent.new(AMC::UserContent::Kind::Audio, audio: audio), ids) }
    expect_raises(Crig::EncodeError) { AMW::MessagesContent.user(AMC::UserContent.new(AMC::UserContent::Kind::Video, video: video), ids) }
    document = AMC::Document.new(AMC::DocumentSourceKind.string("plain"), nil, JSON.parse(%({"citations":{"enabled":"yes"}})))
    expect_raises(Crig::EncodeError) { AMW::MessagesContent.user(AMC::UserContent.new(AMC::UserContent::Kind::Document, document: document), ids) }
  end
  it "sends text-family documents as decoded text" do
    [
      {AMC::DocumentSourceKind.base64("cmlnLG1hdHJpeAoxLDIK"), AMC::DocumentMediaType::CSV, "rig,matrix\n1,2\n"},
      {AMC::DocumentSourceKind.base64("cGxhaW4gdGV4dA=="), AMC::DocumentMediaType::TXT, "plain text"},
      {AMC::DocumentSourceKind.string("# notes"), AMC::DocumentMediaType::MARKDOWN, "# notes"},
      {AMC::DocumentSourceKind.string("untyped"), nil, "untyped"},
    ].each do |source, type, text|
      sent = AMW::MessagesContent.document_source(AMC::Document.new(source, type))
      sent.should eq(JSON.parse({"type" => "text", "media_type" => "text/plain", "data" => text}.to_json))
    end
  end
end
