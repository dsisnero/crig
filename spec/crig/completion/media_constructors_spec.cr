require "../../spec_helper"

# v0.44.0's media constructors name their source encoding (#2685): `audio` and
# `document` become `audio_base64` and `document_text`, `document_base64` joins
# them, and each one says whether it holds base64 data, raw bytes, a URL or
# text — so a caller cannot read a constructor as "the" audio/document form and
# silently pick the wrong encoding.
describe "media content constructors" do
  it "name their source encoding" do
    audio = Crig::Completion::UserContent.audio_base64("UklGRg==", Crig::Completion::AudioMediaType::WAV)
    audio.audio.not_nil!.data.should eq(Crig::Completion::DocumentSourceKind.base64("UklGRg=="))

    video = Crig::Completion::UserContent.video_base64("AAAA", Crig::Completion::VideoMediaType::MP4)
    video.video.not_nil!.data.should eq(Crig::Completion::DocumentSourceKind.base64("AAAA"))

    document = Crig::Completion::UserContent.document_base64("JVBERi0=", Crig::Completion::DocumentMediaType::PDF)
    document.document.not_nil!.data.should eq(Crig::Completion::DocumentSourceKind.base64("JVBERi0="))

    # Text is text: `document_text` keeps the string source, not a base64 one.
    text = Crig::Completion::UserContent.document_text("# Notes", Crig::Completion::DocumentMediaType::MARKDOWN)
    text.document.not_nil!.data.should eq(Crig::Completion::DocumentSourceKind.string("# Notes"))

    # The other encodings keep their own names.
    raw = Crig::Completion::UserContent.audio_raw(Bytes[1, 2, 3], Crig::Completion::AudioMediaType::MP3)
    raw.audio.not_nil!.data.should eq(Crig::Completion::DocumentSourceKind.raw(Bytes[1, 2, 3]))
    url = Crig::Completion::UserContent.document_url("https://example.com/a.pdf", Crig::Completion::DocumentMediaType::PDF)
    url.document.not_nil!.data.should eq(Crig::Completion::DocumentSourceKind.url("https://example.com/a.pdf"))
  end

  it "no longer offers the encoding-blind names" do
    Crig::Completion::UserContent.responds_to?(:audio).should be_false
    Crig::Completion::UserContent.responds_to?(:document).should be_false
    Crig::Completion::UserContent.responds_to?(:audio_base64).should be_true
    Crig::Completion::UserContent.responds_to?(:document_text).should be_true
    Crig::Completion::UserContent.responds_to?(:document_base64).should be_true
  end
end
