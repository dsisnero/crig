require "../../../../spec_helper"

# The OpenAI family's image-generation wire (upstream
# `providers/openai/wire/modality.rs`'s `Images`/`ImagesDecoder`): the dialect
# names the body, and the body names the reply shape — a JSON envelope for
# OpenAI, xAI, Hyperbolic and Venice, the image bytes themselves for the
# Hugging Face router.
private def image_request(
  prompt : String = "a cat",
  width : Int32 = 1024,
  height : Int32 = 1024,
  additional_params : JSON::Any? = nil,
) : Crig::ImageGenerationRequest
  Crig::ImageGenerationRequest.new(prompt, width, height, additional_params)
end

private def image_body(
  config : Crig::Providers::OpenAI::OpenAIConfig,
  model : String,
  request : Crig::ImageGenerationRequest,
) : JSON::Any
  encoded = config.image_generation(model).encode(request, Crig::Wire::Mode::Unary)
  JSON.parse(String.new(encoded.body.bytes || Bytes.empty))
end

private def image_response(
  config : Crig::Providers::OpenAI::OpenAIConfig,
  model : String,
  reply : String,
) : Crig::ImageGenerationResponse
  Crig::Driver::Model.new(
    config.image_generation(model),
    WireSpecLocalTransport.new(
      [Crig::HttpClient::WireFrame.text(reply)],
      request_id: "req-1",
      document: JSON.parse(reply),
    ),
  ).call(image_request)
end

describe "OpenAI image-generation wire (v0.43)" do
  # Ported from `providers/openai/wire/modality/tests.rs`'s
  # `the_xai_image_body_and_reply_differ_from_openais`: xAI takes no `size`,
  # asks for base64, and its reply carries no `created`.
  it "sends xAI's body and decodes its created-less reply, unlike OpenAI's" do
    xai = Crig::Providers::OpenAI::OpenAIConfig
      .with_key(Crig::Providers::OpenAI::Wire::Dialects::XAI, "xai-key")
    request = image_request

    encoded = xai.image_generation("grok-imagine-image-pro").encode(request, Crig::Wire::Mode::Unary)
    # Crystal's request carries the request target; the host lives with the
    # transport (documented divergence from upstream's full-URI assertion).
    encoded.request.resource.should eq("/v1/images/generations")
    body = image_body(xai, "grok-imagine-image-pro", request)
    body["response_format"].as_s.should eq("b64_json")
    body["aspect_ratio"].as_s.should eq("1:1")
    body["size"]?.should be_nil

    # OpenAI's own body is the other shape.
    openai = image_body(Crig::Providers::OpenAI::OpenAIConfig.new("sk"), "gpt-image-1", request)
    openai["size"].as_s.should eq("1024x1024")
    openai["aspect_ratio"]?.should be_nil

    # xAI's reply carries no `created`, which the shared reply shape used to
    # require — every xAI image call would have failed to decode.
    response = image_response(xai, "grok-imagine-image-pro", %({"data":[{"b64_json":"aGk="}]}))
    response.image.should eq(Slice[0x68_u8, 0x69_u8])
    response.provider.should eq("xai")
  end

  it "sends OpenAI's model, prompt and size, and keeps the reply document" do
    config = Crig::Providers::OpenAI::OpenAIConfig.new("sk")
    request = image_request(prompt: "a red fox", width: 1536, height: 1024)

    body = image_body(config, "gpt-image-1", request)
    body["model"].as_s.should eq("gpt-image-1")
    body["prompt"].as_s.should eq("a red fox")
    body["size"].as_s.should eq("1536x1024")
    # `response_format` is deliberately absent: OpenAI's schema rejects it,
    # and a compatible endpoint that takes it gets it through
    # `additional_params`.
    body["response_format"]?.should be_nil

    reply = %({"created":1,"data":[{"b64_json":"aGk="}]})
    response = image_response(config, "gpt-image-1", reply)
    response.image.should eq(Slice[0x68_u8, 0x69_u8])
    response.provider.should eq("openai")
    response.provider_request_id.should eq("req-1")
    response.raw.should eq(JSON.parse(reply))
  end

  it "sends Hyperbolic's model_name and dimensions and reads its keyed images" do
    config = Crig::Providers::OpenAI::OpenAIConfig
      .with_key(Crig::Providers::OpenAI::Wire::Dialects::HYPERBOLIC, "hb-key")
    request = image_request(prompt: "a castle", width: 512, height: 768)

    encoded = config.image_generation("FLUX.1-schnell").encode(request, Crig::Wire::Mode::Unary)
    encoded.request.resource.should eq("/v1/image/generation")
    body = image_body(config, "FLUX.1-schnell", request)
    body["model_name"].as_s.should eq("FLUX.1-schnell")
    body["prompt"].as_s.should eq("a castle")
    body["width"].as_i.should eq(512)
    body["height"].as_i.should eq(768)

    response = image_response(config, "FLUX.1-schnell", %({"images":[{"image":"aGk="}]}))
    response.image.should eq(Slice[0x68_u8, 0x69_u8])
  end

  it "sends Venice's width and height and reads its bare base64 images" do
    config = Crig::Providers::OpenAI::OpenAIConfig
      .with_key(Crig::Providers::OpenAI::Wire::Dialects::VENICE, "venice-key")
    request = image_request(prompt: "a lighthouse", width: 640, height: 480)

    encoded = config.image_generation("venice-sd35").encode(request, Crig::Wire::Mode::Unary)
    # Venice's base URL already carries `/api/v1`, and its image path is not
    # under it.
    encoded.request.resource.should eq("/api/v1/image/generate")
    body = image_body(config, "venice-sd35", request)
    body["model"].as_s.should eq("venice-sd35")
    body["prompt"].as_s.should eq("a lighthouse")
    body["width"].as_i.should eq(640)
    body["height"].as_i.should eq(480)

    reply = %({"id":"img-1","images":["aGk="],"timing":{"generation":1.5}})
    response = image_response(config, "venice-sd35", reply)
    response.image.should eq(Slice[0x68_u8, 0x69_u8])
    # The metadata beside the images is kept whole on the reply document.
    response.raw["id"].as_s.should eq("img-1")
    response.raw["timing"]["generation"].as_f.should eq(1.5)
  end

  it "addresses the Hugging Face router by model and decodes the raw image bytes" do
    config = Crig::Providers::OpenAI::OpenAIConfig
      .with_key(Crig::Providers::OpenAI::Wire::Dialects::HUGGINGFACE, "hf-key")
    request = image_request(prompt: "a badger", width: 256, height: 512)

    encoded = config.image_generation("black-forest-labs/FLUX.1-schnell")
      .encode(request, Crig::Wire::Mode::Unary)
    encoded.request.resource.should eq("/black-forest-labs/FLUX.1-schnell")
    body = image_body(config, "black-forest-labs/FLUX.1-schnell", request)
    # The router takes none of OpenAI's fields and names no model in the body.
    body["model"]?.should be_nil
    body["inputs"].as_s.should eq("a badger")
    body["parameters"]["width"].as_i.should eq(256)
    body["parameters"]["height"].as_i.should eq(512)

    image = Slice[0xff_u8, 0xd8_u8, 0xff_u8, 0xe0_u8]
    response = Crig::Driver::Model.new(
      config.image_generation("black-forest-labs/FLUX.1-schnell"),
      WireSpecLocalTransport.new([Crig::HttpClient::WireFrame.bytes(image)]),
    ).call(request)

    response.image.should eq(image)
    response.provider.should eq("huggingface")
    # The image is already the payload and the reply is not a document, so
    # `raw` stays null rather than restating the bytes.
    response.raw.raw.should be_nil
  end

  it "merges additional params last, so they can override what the body derives" do
    config = Crig::Providers::OpenAI::OpenAIConfig.new("sk")
    request = image_request(
      additional_params: JSON.parse(%({"size":"512x512","response_format":"b64_json"})),
    )

    body = image_body(config, "gpt-image-1", request)
    body["size"].as_s.should eq("512x512")
    body["response_format"].as_s.should eq("b64_json")
  end

  it "fails a reply that names no image" do
    error = expect_raises(Crig::ProviderError, /missing image data/) do
      image_response(
        Crig::Providers::OpenAI::OpenAIConfig.new("sk"),
        "gpt-image-1",
        %({"created":1,"data":[]}),
      )
    end
    error.kind.should eq(Crig::ErrorKind::Response)
  end

  it "fails a reply whose image is not base64" do
    error = expect_raises(Crig::ProviderError) do
      image_response(
        Crig::Providers::OpenAI::OpenAIConfig.new("sk"),
        "gpt-image-1",
        %({"data":[{"b64_json":"not base64!"}]}),
      )
    end
    error.kind.should eq(Crig::ErrorKind::Response)
  end
end
