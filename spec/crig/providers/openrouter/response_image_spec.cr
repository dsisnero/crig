require "../../../spec_helper"

private def openrouter_image_response(url : String) : Crig::Providers::OpenRouter::CompletionResponse
  Crig::Providers::OpenRouter::CompletionResponse.from_json(%({
    "id":"resp_img","object":"chat.completion","created":1,"model":"google/gemini-flash-image-preview",
    "choices":[{"index":0,"finish_reason":"stop","message":{
      "role":"assistant","content":"Here is your image.",
      "images":[{"type":"image_url","image_url":{"url":#{url.to_json}}}]
    }}]
  }))
end

describe "OpenRouter generated response images" do
  it "normalizes data-url images as response-only base64 core content" do
    response = openrouter_image_response("data:image/png;base64,iVBORw0KGgo=")

    choice = response.to_completion_response.choice
    image = choice.find(&.kind.image?).not_nil!.image.not_nil!
    choice.compact_map(&.text).map(&.text).should eq(["Here is your image."])
    image.data.kind.base64?.should be_true
    image.data.string_value.should eq("iVBORw0KGgo=")
    image.media_type.should eq(Crig::Completion::ImageMediaType::PNG)
    Crig::Providers::OpenRouter.openrouter_response_image?(image).should be_true
  end

  it "normalizes URL images as response-only core content" do
    response = openrouter_image_response("https://example.com/generated.png")

    image = response.to_completion_response.choice.find(&.kind.image?).not_nil!.image.not_nil!
    image.data.kind.url?.should be_true
    image.data.string_value.should eq("https://example.com/generated.png")
    image.media_type.should be_nil
    Crig::Providers::OpenRouter.openrouter_response_image?(image).should be_true
  end

  it "omits response-only images from subsequent assistant history" do
    response = openrouter_image_response("data:image/png;base64,iVBORw0KGgo=")
    image = response.to_completion_response.choice.find(&.kind.image?).not_nil!
    text = Crig::Completion::AssistantContent.text("Here is your image.")

    mixed = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([text, image] of (Crig::Completion::UserContent | Crig::Completion::AssistantContent)),
    )
    image_only = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(image),
    )

    replay = Crig::Providers::OpenRouter::Message.from_core_message(mixed)
    replay.size.should eq(1)
    replay.first.assistant_content.map(&.text).should eq(["Here is your image."])
    replay.first.to_json_value.should eq(JSON.parse(%({
      "role":"assistant",
      "content":[{"type":"text","text":"Here is your image."}]
    })))
    Crig::Providers::OpenRouter::Message.from_core_message(image_only).should eq([] of Crig::Providers::OpenRouter::Message)
  end

  it "rejects ordinary assistant images in replayed history" do
    image = Crig::Completion::AssistantContent.image_base64(
      "abc",
      Crig::Completion::ImageMediaType::PNG,
    )
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(image),
    )

    expect_raises(Crig::Completion::CompletionError, /OpenRouter does not support assistant image content/) do
      Crig::Providers::OpenRouter::Message.from_core_message(message)
    end
  end
end
