require "../../../../spec_helper"

# Ported from `providers/openai/responses_api/wire/tests.rs` (v0.44.0): the
# media matrix each Responses dialect answers for its own endpoint, decided by
# the wire's replay target rather than by each encoder.
private alias RsC = Crig::Completion
private alias RsH = Crig::Completion::History
private alias RsW = Crig::Providers::OpenAI
private alias RsD = Crig::Providers::OpenAI::Wire::Dialects

private def rs_responses(dialect : Crig::Providers::OpenAI::Wire::Dialect, model : String) : RsW::Responses
  Crig::Providers::OpenAI::OpenAIConfig.with_key(dialect, "test-key").responses(model)
end

private def rs_image(data : RsC::DocumentSourceKind, media : RsC::ImageMediaType? = nil) : RsC::Image
  RsC::Image.new(data, media)
end

private def rs_document(data : RsC::DocumentSourceKind, media : RsC::DocumentMediaType? = nil) : RsC::Document
  RsC::Document.new(data, media)
end

describe "the Responses wire's media matrix" do
  it "encodes what each dialect's endpoint reads" do
    png = rs_image(RsC::DocumentSourceKind.base64("iVBORw0KGgo="), RsC::ImageMediaType::PNG)
    untyped = rs_image(RsC::DocumentSourceKind.base64("AAAA"))
    url = rs_image(RsC::DocumentSourceKind.url("https://example.com/a.png"))
    image_file = rs_image(RsC::DocumentSourceKind.file_id("file-image"))
    string = rs_image(RsC::DocumentSourceKind.string("an image"))
    pdf = rs_document(RsC::DocumentSourceKind.base64("JVBERi0="), RsC::DocumentMediaType::PDF)
    pdf_url = rs_document(RsC::DocumentSourceKind.url("https://example.com/a.pdf"))
    text = rs_document(RsC::DocumentSourceKind.string("plain"), RsC::DocumentMediaType::TXT)
    csv = rs_document(RsC::DocumentSourceKind.base64("YSxi"), RsC::DocumentMediaType::CSV)
    document_file = rs_document(RsC::DocumentSourceKind.file_id("file-document"))
    audio = RsC::Audio.new(RsC::DocumentSourceKind.base64("SUQz"), RsC::AudioMediaType::MP3)
    video = RsC::Video.new(RsC::DocumentSourceKind.url("https://example.com/a.mp4"), RsC::VideoMediaType::MP4)

    # (dialect, model, image file ids, document file ids)
    [
      {RsD::OPENAI, "gpt-4o", true, true},
      {RsD::XAI, "grok-4", false, true},
      {RsD::CHATGPT, "gpt-5.4", false, false},
      {RsD::COPILOT, "gpt-5.3-codex", false, false},
    ].each do |(dialect, model, image_files, document_files)|
      wire = rs_responses(dialect, model)
      target = wire.replay_target
      name = dialect.name
      encodes = ->(media : RsH::Media) { target.encodes(model, media) }

      [RsH::Place::User, RsH::Place::ToolResult].each do |place|
        encodes.call(RsH::Media.new(png, place)).should be_true
        encodes.call(RsH::Media.new(url, place)).should be_true
        encodes.call(RsH::Media.new(image_file, place)).should eq(image_files), name
        encodes.call(RsH::Media.new(untyped, place)).should be_false
        encodes.call(RsH::Media.new(string, place)).should be_false
      end
      encodes.call(RsH::Media.new(png, RsH::Place::Assistant)).should be_false
      encodes.call(RsH::Media.new(audio)).should be_false
      encodes.call(RsH::Media.new(video)).should be_false
      encodes.call(RsH::Media.new(pdf)).should be_true
      encodes.call(RsH::Media.new(pdf_url)).should be_true
      encodes.call(RsH::Media.new(text)).should be_true
      # Text data goes as its text, never as a file part.
      encodes.call(RsH::Media.new(csv)).should be_false
      encodes.call(RsH::Media.new(document_file)).should eq(document_files), name
    end
  end
end
