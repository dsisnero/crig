require "../../../spec_helper"

# Ported from `providers/openai/completion/tests.rs`
# (`video_url_with_unrecognized_mime_stays_a_url_on_the_wire`) and the
# `message::UserContent::Video` arm of `completion/mod.rs`'s `TryFrom`
# (upstream #2613): a video part travels as a `video_url` content part, a data
# URI keeps the mime type the caller gave it rather than being reparsed, and a
# source the part cannot carry is refused rather than dropped.
private def video_body(content : Crig::Completion::UserContent, provider : String = "openai") : JSON::Any
  message = Crig::Completion::Message.new(
    Crig::Completion::Message::Role::User,
    [content.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
  )
  request = Crig::Completion::Request::CompletionRequest.new(chat_history: [message])
  body = openai_chat_body("gpt-4o", request, provider: provider)["messages"].as_a.first["content"]
  body
end

private def video_part(content : Crig::Completion::UserContent) : JSON::Any
  # OpenAI, Azure and Mistral take no video part; a compatible dialect does.
  body = video_body(content, provider: "groq")
  body.as_a? ? body.as_a.first : body
end

describe "OpenAI Chat video content parts (v0.43)" do
  it "keeps an unrecognized mime type's data URI as a URL on the wire" do
    original = "data:video/quicktime;base64,AAAA"
    part = video_part(Crig::Completion::UserContent.video_url(original))

    part.should eq(JSON.parse(
      %({"type":"video_url","video_url":{"url":"#{original}"}})
    ))
  end

  it "builds a data URI from base64 bytes and their media type" do
    part = video_part(
      Crig::Completion::UserContent.video_base64("AAAA", Crig::Completion::VideoMediaType::MP4)
    )

    part.should eq(JSON.parse(
      %({"type":"video_url","video_url":{"url":"data:video/mp4;base64,AAAA"}})
    ))
  end

  it "omits a video the dialect cannot receive in that form, stating why" do
    video_body(Crig::Completion::UserContent.video_raw(Bytes[1, 2, 3]))
      .as_s.should contain("omitted")
  end
end
