require "../../../spec_helper"

# Ported from `providers/openai/completion/tests.rs`
# (`video_url_with_unrecognized_mime_stays_a_url_on_the_wire`) and the
# `message::UserContent::Video` arm of `completion/mod.rs`'s `TryFrom`
# (upstream #2613): a video part travels as a `video_url` content part, a data
# URI keeps the mime type the caller gave it rather than being reparsed, and a
# source the part cannot carry is refused rather than dropped.
private def video_messages(content : Crig::Completion::UserContent)
  message = Crig::Completion::Message.new(
    Crig::Completion::Message::Role::User,
    [content.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
  )
  Crig::Providers::OpenAI::Chat::Message.from_core_message(message)
end

private def video_part(content : Crig::Completion::UserContent) : Crig::Providers::OpenAI::Chat::UserContent
  messages = video_messages(content)
  messages.size.should eq(1)
  messages.first.user_content.not_nil!.first
end

describe "OpenAI Chat video content parts (v0.43)" do
  it "keeps an unrecognized mime type's data URI as a URL on the wire" do
    original = "data:video/quicktime;base64,AAAA"
    part = video_part(Crig::Completion::UserContent.video_url(original))

    part.kind.video?.should be_true
    part.to_json_value.should eq(JSON.parse(
      %({"type":"video_url","video_url":{"url":"#{original}"}})
    ))
  end

  it "builds a data URI from base64 bytes and their media type" do
    part = video_part(
      Crig::Completion::UserContent.video_base64("AAAA", Crig::Completion::VideoMediaType::MP4)
    )

    part.to_json_value.should eq(JSON.parse(
      %({"type":"video_url","video_url":{"url":"data:video/mp4;base64,AAAA"}})
    ))
  end

  it "refuses a video it cannot spell and one without a media type" do
    expect_raises(Crig::EncodeError, /Raw bytes not supported for video/) do
      video_messages(Crig::Completion::UserContent.video_raw(Bytes[1, 2, 3]))
    end

    expect_raises(Crig::EncodeError, /Video media type required for base64 encoding/) do
      video_messages(Crig::Completion::UserContent.video_base64("AAAA"))
    end
  end

  it "reads a video part back as core video content" do
    message = Crig::Providers::OpenAI::Chat::Message.from_json_value(JSON.parse(%({
      "role": "user",
      "content": [{"type": "video_url", "video_url": {"url": "https://example.test/a.mp4"}}]
    })))

    core = message.to_core_message
    video = core.content.first.as(Crig::Completion::UserContent).video.not_nil!
    video.data.kind.url?.should be_true
    video.data.string_value.should eq("https://example.test/a.mp4")
  end
end
