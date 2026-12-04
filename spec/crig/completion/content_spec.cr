require "../../spec_helper"
describe Crig::Completion::MimeType do
  it "round-trips known media types" do
    image = Crig::Completion::MimeType.from_mime_type("image/png")
    document = Crig::Completion::MimeType.from_mime_type("text/plain")
    audio = Crig::Completion::MimeType.from_mime_type("audio/mp3")
    video = Crig::Completion::MimeType.from_mime_type("video/webm")

    image.should_not be_nil
    document.should_not be_nil
    audio.should_not be_nil
    video.should_not be_nil

    Crig::Completion::MimeType.to_mime_type(image.as(Crig::Completion::MediaType)).should eq("image/png")
    Crig::Completion::MimeType.to_mime_type(document.as(Crig::Completion::MediaType)).should eq("text/plain")
    Crig::Completion::MimeType.to_mime_type(audio.as(Crig::Completion::MediaType)).should eq("audio/mp3")
    Crig::Completion::MimeType.to_mime_type(video.as(Crig::Completion::MediaType)).should eq("video/webm")
  end
end

describe Crig::Completion::DocumentSourceKind do
  it "round-trips json variants" do
    variants = [
      Crig::Completion::DocumentSourceKind.url("https://example.com/file"),
      Crig::Completion::DocumentSourceKind.base64("Zm9v"),
      Crig::Completion::DocumentSourceKind.raw(Bytes[1_u8, 2_u8, 3_u8]),
      Crig::Completion::DocumentSourceKind.string("hello"),
      Crig::Completion::DocumentSourceKind.unknown,
    ]

    variants.each do |variant|
      roundtrip = Crig::Completion::DocumentSourceKind.from_json(variant.to_json)

      roundtrip.kind.should eq(variant.kind)
      roundtrip.string_value.should eq(variant.string_value)
      roundtrip.bytes_value.should eq(variant.bytes_value)
    end
  end
end

describe Crig::Completion::Reasoning do
  it "stores the reasoning text and whether the provider withheld it" do
    reasoning = Crig::Completion::Reasoning.new("think")
    reasoning.text.should eq("think")
    reasoning.redacted?.should be_false
    JSON.parse(reasoning.to_json).should eq(JSON.parse(%({"text":"think"})))
  end

  it "keeps provider signatures and ciphertext in the provider item, not the text" do
    block = Crig::Completion::AssistantContent.new(
      Crig::Completion::AssistantContent::Kind::Reasoning,
      reasoning: Crig::Completion::Reasoning.new("", redacted: true),
    ).with_native(JSON.parse(%({"type":"reasoning","encrypted_content":"enc"})))

    reasoning = block.reasoning.not_nil!
    reasoning.text.should eq("")
    reasoning.redacted?.should be_true
    block.native_item.not_nil!["encrypted_content"].should eq("enc")
  end
end

describe Crig::Completion::ToolResultContent, tags: %w[completion content] do
  it "parses text tool output" do
    content = Crig::Completion::ToolResultContent.from_tool_output("plain text")
    text = content.first.text
    text.should_not be_nil

    content.first.kind.text?.should be_true
    text.as(Crig::Completion::Text).text.should eq("plain text")
  end

  it "parses image tool output" do
    content = Crig::Completion::ToolResultContent.from_tool_output(%({"type":"image","data":"https://example.com/image.png","mimeType":"image/png"}))
    image = content.first.image
    image.should_not be_nil

    content.first.kind.image?.should be_true
    image.as(Crig::Completion::Image).try_into_url.should eq("https://example.com/image.png")
  end

  it "builds raw image content helpers" do
    content = Crig::Completion::ToolResultContent.image_raw(Bytes[1_u8, 2_u8], Crig::Completion::ImageMediaType::PNG)
    image = content.image

    content.kind.image?.should be_true
    image.should_not be_nil
    image.as(Crig::Completion::Image).data.kind.raw?.should be_true
  end
end

describe Crig::Completion::Usage, tags: %w[completion usage] do
  it "accumulates usage totals" do
    a = Crig::Completion::Usage.new(
      input_tokens: 1,
      output_tokens: 2,
      total_tokens: 3,
      cached_input_tokens: 4,
    )
    b = Crig::Completion::Usage.new(
      input_tokens: 10,
      output_tokens: 20,
      total_tokens: 30,
      cached_input_tokens: 40,
    )

    (a + b).should eq(
      Crig::Completion::Usage.new(
        input_tokens: 11,
        output_tokens: 22,
        total_tokens: 33,
        cached_input_tokens: 44,
      )
    )
  end

  it "supports in-place accumulation" do
    usage = Crig::Completion::Usage.new(input_tokens: 1, output_tokens: 2, total_tokens: 3, cached_input_tokens: 4)
    usage.add!(Crig::Completion::Usage.new(input_tokens: 10, output_tokens: 20, total_tokens: 30, cached_input_tokens: 40))

    usage.should eq(
      Crig::Completion::Usage.new(
        input_tokens: 11,
        output_tokens: 22,
        total_tokens: 33,
        cached_input_tokens: 44,
      )
    )
  end

  it "reports whether any usage counter was sent" do
    Crig::Completion::Usage.new.is_reported?.should be_false
    Crig::Completion::Usage.new(input_tokens: 0, output_tokens: 0, total_tokens: 0).is_reported?.should be_true
    Crig::Completion::Usage.new(input_tokens: 1).is_reported?.should be_true
    Crig::Completion::Usage.new(output_tokens: 5).is_reported?.should be_true
    Crig::Completion::Usage.new(total_tokens: 3).is_reported?.should be_true
    Crig::Completion::Usage.new(cached_input_tokens: 2).is_reported?.should be_true
  end
end

describe Crig::Completion::CompletionResponse do
  it "stores assistant content, usage, and raw response" do
    response = Crig::Completion::CompletionResponse(String).new(
      Crig::OneOrMany(Crig::Completion::AssistantContent).one(Crig::Completion::AssistantContent.text("hello")),
      Crig::Completion::Usage.new(input_tokens: 1, output_tokens: 2, total_tokens: 3),
      "raw",
      "resp-1",
    )

    response.choice.first.kind.text?.should be_true
    response.usage.total_tokens.should eq(3)
    response.raw_response.should eq("raw")
    response.origin.response_id.should eq("resp-1")
  end
end

describe Crig::Completion::ToolDefinition, tags: %w[completion tool] do
  it "round-trips via JSON::Serializable" do
    definition = Crig::Completion::ToolDefinition.new(
      "weather",
      "Fetch weather",
      JSON.parse(%({"type":"object"}))
    )

    parsed = Crig::Completion::ToolDefinition.from_json(definition.to_json)

    parsed.name.should eq("weather")
    parsed.description.should eq("Fetch weather")
    parsed.parameters["type"].as_s.should eq("object")
  end
end
