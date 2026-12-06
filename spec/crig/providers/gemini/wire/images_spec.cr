require "../../../../spec_helper"

# Gemini's image-generation wire (upstream `providers/gemini/image_generation.rs`
# and `image_generation/tests.rs`): `generateContent` asked for image output,
# whose reply carries the image base64-encoded in an `inlineData` part.
private def gemini_image_wire
  Crig::Providers::Gemini::Wire::Images.new(
    Crig::Providers::Gemini::GeminiConfig.new("test-key", "http://127.0.0.1:1"),
    "gemini-2.5-flash-image",
  )
end

private def gemini_image_request(
  prompt : String = "Generate an image of an axolotl",
  width : Int32 = 1024,
  height : Int32 = 1024,
  additional_params : JSON::Any? = nil,
) : Crig::ImageGenerationRequest
  Crig::ImageGenerationRequest.new(prompt, width, height, additional_params)
end

private def gemini_image_body(request : Crig::ImageGenerationRequest) : JSON::Any
  encoded = gemini_image_wire.encode(request, Crig::Wire::Mode::Unary)
  JSON.parse(String.new(encoded.body.not_nil!.bytes.not_nil!))
end

private def gemini_image_call(request : Crig::ImageGenerationRequest, reply : String)
  model = Crig::Driver::Model.new(
    gemini_image_wire,
    WireSpecLocalTransport.new([Crig::HttpClient::WireFrame.text(reply)], document: Crig::JSONUtils.parse_full_width(reply)),
  )
  model.call(request)
end

describe Crig::Providers::Gemini::Wire::Images do
  it "encodes the generate_content image shape" do
    # Ported from `image_generation/tests.rs::request_body_uses_gemini_image_generation_shape`.
    gemini_image_wire.encode(gemini_image_request, Crig::Wire::Mode::Unary)
      .request.resource.should eq("/v1beta/models/gemini-2.5-flash-image:generateContent?key=test-key")

    body = gemini_image_body(gemini_image_request)
    body["contents"][0]["role"].as_s.should eq("user")
    body["contents"][0]["parts"][0]["text"].as_s.should eq("Generate an image of an axolotl")
    body["generationConfig"]["responseModalities"].should eq(JSON.parse(%(["IMAGE"])))
    body["generationConfig"]["imageConfig"]["aspectRatio"].as_s.should eq("1:1")
  end

  it "lets additional params override the image config" do
    # Ported from `request_body_allows_additional_params_to_override_image_config`.
    body = gemini_image_body(
      gemini_image_request(
        additional_params: JSON.parse(%({"generationConfig":{"imageConfig":{"aspectRatio":"16:9","imageSize":"2K"}}})),
      ),
    )
    body["generationConfig"]["imageConfig"]["aspectRatio"].as_s.should eq("16:9")
    body["generationConfig"]["imageConfig"]["imageSize"].as_s.should eq("2K")
    # The derived modality survives the deep merge.
    body["generationConfig"]["responseModalities"].should eq(JSON.parse(%(["IMAGE"])))
  end

  it "derives the aspect ratio from the requested dimensions" do
    {
      {1024, 1024} => "1:1",
      # Upstream's table reads inverted against intuition — it multiplies the
      # *width* to match the *height* — so a landscape pair asks for "9:16" and
      # a portrait one for "16:9". The port mirrors the table rather than
      # correcting it.
      {1024, 768} => "3:4",
      {768, 1024} => "4:3",
      {1600, 900} => "9:16",
      {900, 1600} => "16:9",
      {512, 912}  => nil,
    }.each do |(width, height), expected|
      ratio = gemini_image_body(gemini_image_request(width: width, height: height))["generationConfig"]["imageConfig"]["aspectRatio"]?
      ratio.try(&.as_s).should eq(expected)
    end
  end

  it "decodes the first non-thought inline image" do
    # Ported from `response_parsing_returns_first_non_thought_inline_image`.
    reply = %({
      "candidates":[{"content":{"role":"model","parts":[
        {"text":"Here you go"},
        {"thought":true,"inlineData":{"mimeType":"image/png","data":"#{Base64.strict_encode("thought image")}"}},
        {"thought":false,"inlineData":{"mimeType":"image/png","data":"#{Base64.strict_encode("final image")}"}}
      ]},"finishReason":"STOP"}],
      "modelVersion":"gemini-2.5-flash-image",
      "responseId":"response-id",
      "usageMetadata":{"promptTokenCount":1,"candidatesTokenCount":1,"totalTokenCount":2}
    })

    response = gemini_image_call(gemini_image_request, reply)

    response.image.should eq("final image".to_slice)
    response.provider.should eq("gcp.gemini")
    response.model.should eq("gemini-2.5-flash-image")
    response.response_id.should eq("response-id")
    response.usage.input_tokens.should eq(1)
    response.usage.total_tokens.should eq(2)
  end

  it "decodes the recorded nano-banana reply" do
    # Ported from `image_generation/tests.rs::the_wire_decodes_a_recorded_image_reply`:
    # the cassette's PNG truncated to its signature and `IHDR` chunk header.
    reply = %({"candidates":[{"content":{"parts":[{"inlineData":{"data":"iVBORw0KGgoAAAANSUhEUgAA","mimeType":"image/png"}}],"role":"model"},"finishReason":"STOP","index":0}],"modelVersion":"gemini-2.5-flash-image","responseId":"id_REDACTED_1","usageMetadata":{"candidatesTokenCount":1290,"candidatesTokensDetails":[{"modality":"IMAGE","tokenCount":1290}],"promptTokenCount":15,"promptTokensDetails":[{"modality":"TEXT","tokenCount":15}],"serviceTier":"standard","totalTokenCount":1305}})

    response = gemini_image_call(gemini_image_request("a banana"), reply)

    response.image.should eq(Bytes[
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00,
      0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00,
    ])
    response.model.should eq("gemini-2.5-flash-image")
    response.response_id.should eq("id_REDACTED_1")
    response.usage.input_tokens.should eq(15)
    response.usage.output_tokens.should eq(1290)
    response.usage.total_tokens.should eq(1305)
  end

  it "rejects a text-only reply" do
    # Ported from `response_parsing_rejects_text_only_response`.
    reply = %({"candidates":[{"content":{"role":"model","parts":[{"text":"No image"}]},"finishReason":"STOP"}],"modelVersion":"gemini-2.5-flash-image","responseId":"response-id"})

    error = expect_raises(Crig::ProviderError) { gemini_image_call(gemini_image_request, reply) }
    error.message.to_s.should contain("did not include image data")
  end

  it "reports a blocked prompt's candidate-less reply as missing image data" do
    # Ported from `a_blocked_prompt_reply_parses_as_a_candidate_less_response`:
    # a blocked prompt is a successful document holding only `promptFeedback`,
    # so it parses and is reported as carrying no image.
    reply = %({"promptFeedback":{"blockReason":"SAFETY"}})

    error = expect_raises(Crig::ProviderError) { gemini_image_call(gemini_image_request, reply) }
    error.message.to_s.should contain("did not include image data")
  end
end

# The media reply reads its counters from the frame's own tokens (the Phase 9
# numeric boundary), so a count past the signed range keeps its value.
describe "Gemini image replies at full width" do
  it "keeps a full-width usage count exact" do
    maximal = UInt64::MAX
    reply = %({"candidates":[{"content":{"parts":[{"inlineData":{"data":"iVBORw0KGgoAAAANSUhEUgAA","mimeType":"image/png"}}],"role":"model"},"finishReason":"STOP"}],"modelVersion":"gemini-2.5-flash-image","responseId":"img-max","usageMetadata":{"promptTokenCount":#{maximal - 1},"candidatesTokenCount":2}})

    response = gemini_image_call(gemini_image_request("a banana"), reply)

    response.image.should eq(Base64.decode("iVBORw0KGgoAAAANSUhEUgAA"))
    response.usage.input_tokens.should eq(maximal - 1)
    response.usage.output_tokens.should eq(2)
    response.usage.total_tokens.should eq(maximal)
  end
end
