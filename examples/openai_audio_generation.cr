require "../src/crig"

module Crig::Examples::OpenAIAudioGeneration
  DEFAULT_PATH  = "./output.mp3"
  DEFAULT_TEXT  = "The quick brown fox jumps over the lazy dog"
  DEFAULT_VOICE = "alloy"

  # The driver model the client's factory returns (upstream
  # `Client::audio_generation`); there is no provider-specific model type.
  def self.build_model(
    client : Crig::Providers::OpenAI::Client,
    model : String = Crig::Providers::OpenAI::TTS_1,
  )
    client.audio_generation(model)
  end

  def self.build_request(
    text : String = DEFAULT_TEXT,
    voice : String = DEFAULT_VOICE,
  ) : Crig::AudioGenerationRequestBuilder
    Crig::AudioGenerationRequestBuilder.new(text, voice)
  end

  def self.generate(
    model,
    text : String = DEFAULT_TEXT,
    voice : String = DEFAULT_VOICE,
  )
    model.call(build_request(text, voice).build)
  end

  def self.write_audio(response : Crig::AudioGenerationResponse, io : IO) : Nil
    io.write(response.audio)
  end
end
