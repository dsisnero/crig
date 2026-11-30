require "../src/crig"

module Crig::Examples::HuggingFaceImageGeneration
  MODEL          = "stabilityai/stable-diffusion-3-medium-diffusers"
  DEFAULT_PATH   = "./output.png"
  DEFAULT_PROMPT = "A castle sitting upon a large mountain, overlooking the water."

  # The driver model the client's factory returns (upstream
  # `Client::image_generation`); there is no provider-specific model type.
  def self.build_model(
    client : Crig::Providers::OpenAI::CompletionsClient,
    model : String = MODEL,
  )
    client.image_generation(model)
  end

  def self.build_request(
    prompt : String = DEFAULT_PROMPT,
    width : Int32 = 1024,
    height : Int32 = 1024,
  ) : Crig::ImageGenerationRequestBuilder
    Crig::ImageGenerationRequestBuilder.new(prompt)
      .width(width)
      .height(height)
  end

  def self.generate(
    model,
    prompt : String = DEFAULT_PROMPT,
    width : Int32 = 1024,
    height : Int32 = 1024,
  )
    model.call(build_request(prompt, width, height).build)
  end

  def self.write_image(response : Crig::ImageGenerationResponse, io : IO) : Nil
    io.write(response.image)
  end
end
