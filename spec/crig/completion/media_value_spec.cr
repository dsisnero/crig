require "../../spec_helper"

# The values a stored media part carries (upstream `completion/message.rs`,
# #2578): every media enum derives `rename_all = "lowercase"`, so a media type
# stores as `"png"` rather than the variant name, and `DocumentSourceKind`
# derives `rename_all = "camelCase"`, so a file handle stores as `"fileId"`.
# One shape is written wherever a part appears — a user part, an assistant part,
# a tool result's content — so a document reads the same way whichever turn it
# is in.
private def media_value_image : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.image_base64(
    "YWJj",
    Crig::Completion::ImageMediaType::PNG,
    Crig::Completion::ImageDetail::High,
  )
end

private def media_value_user_image : Crig::Completion::UserContent
  Crig::Completion::UserContent.new(
    Crig::Completion::UserContent::Kind::Image,
    image: Crig::Completion::Image.new(
      Crig::Completion::DocumentSourceKind.base64("YWJj"),
      Crig::Completion::ImageMediaType::JPEG,
      Crig::Completion::ImageDetail::Low,
    ),
  )
end

describe "a stored media value" do
  it "names an assistant image's media type the way upstream derives it" do
    media_value_image.to_json.should eq(
      %({"type":"image","data":{"type":"base64","value":"YWJj"},"media_type":"png","detail":"high"}),
    )
  end

  it "names a tool result image's media type the same way" do
    content = Crig::Completion::ToolResultContent.new(
      Crig::Completion::ToolResultContent::Kind::Image,
      image: Crig::Completion::Image.new(
        Crig::Completion::DocumentSourceKind.base64("YWJj"),
        Crig::Completion::ImageMediaType::WEBP,
      ),
    )

    content.to_json.should eq(
      %({"type":"image","data":{"type":"base64","value":"YWJj"},"media_type":"webp"}),
    )
  end

  it "names a user part's media type and document source the way upstream derives them" do
    media_value_user_image.to_json.should eq(
      %({"type":"image","data":{"type":"base64","value":"YWJj"},"media_type":"jpeg","detail":"low"}),
    )

    file = Crig::Completion::UserContent.document_file_id("file_abc")
    file.to_json.should eq(
      %({"type":"document","data":{"type":"fileId","value":"file_abc"}}),
    )

    url = Crig::Completion::UserContent.new(
      Crig::Completion::UserContent::Kind::Audio,
      audio: Crig::Completion::Audio.new(
        Crig::Completion::DocumentSourceKind.url("https://example.test/a.mp3"),
        Crig::Completion::AudioMediaType::MP3,
      ),
    )
    url.to_json.should eq(
      %({"type":"audio","data":{"type":"url","value":"https://example.test/a.mp3"},"media_type":"mp3"}),
    )
  end

  it "reads every media kind back, whichever case it was written in" do
    {
      media_value_user_image,
      Crig::Completion::UserContent.new(
        Crig::Completion::UserContent::Kind::Audio,
        audio: Crig::Completion::Audio.new(
          Crig::Completion::DocumentSourceKind.base64("YQ=="),
          Crig::Completion::AudioMediaType::FLAC,
        ),
      ),
      Crig::Completion::UserContent.new(
        Crig::Completion::UserContent::Kind::Video,
        video: Crig::Completion::Video.new(
          Crig::Completion::DocumentSourceKind.base64("YQ=="),
          Crig::Completion::VideoMediaType::WEBM,
        ),
      ),
      Crig::Completion::UserContent.new(
        Crig::Completion::UserContent::Kind::Document,
        document: Crig::Completion::Document.new(
          Crig::Completion::DocumentSourceKind.base64("YQ=="),
          Crig::Completion::DocumentMediaType::MARKDOWN,
        ),
      ),
    }.each do |part|
      restored = Crig::Completion::UserContent.from_json(part.to_json)

      restored.kind.should eq(part.kind)
      restored.to_json.should eq(part.to_json)
    end
  end

  it "reads a media type written as the variant name, as this port wrote it before" do
    restored = Crig::Completion::AssistantContent.from_json(
      %({"type":"image","data":{"type":"base64","value":"YWJj"},"media_type":"PNG"}),
    )

    restored.image.not_nil!.media_type.should eq(Crig::Completion::ImageMediaType::PNG)

    legacy_kind = Crig::Completion::UserContent.from_json(
      %({"type":"document","data":{"type":"file_id","value":"file_abc"}}),
    )
    legacy_kind.document.not_nil!.data.kind.file_id?.should be_true
  end

  it "names a media type in the helper enum the way upstream names it" do
    Crig::Completion::MediaType.image(Crig::Completion::ImageMediaType::PNG).to_json.should eq(
      %({"Image":"png"}),
    )
    Crig::Completion::MediaType.audio(Crig::Completion::AudioMediaType::MP3).to_json.should eq(
      %({"Audio":"mp3"}),
    )
    Crig::Completion::MediaType.document(Crig::Completion::DocumentMediaType::MARKDOWN).to_json.should eq(
      %({"Document":"markdown"}),
    )
    Crig::Completion::MediaType.video(Crig::Completion::VideoMediaType::WEBM).to_json.should eq(
      %({"Video":"webm"}),
    )
  end
end
