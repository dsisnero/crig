require "../src/crig"

# Each provider's transcription model is the driver model its client's factory
# returns (upstream `Client::transcription`); there is no provider-specific
# model type to name, so these helpers keep the untyped factory return.
module Crig::Examples::Transcription
  def self.whisper_model(
    client : Crig::Providers::OpenAI::Client,
    model : String = Crig::Providers::OpenAI::WHISPER_1,
  )
    client.transcription(model)
  end

  def self.gemini_model(
    client : Crig::Providers::Gemini::Client,
    model : String = Crig::Providers::Gemini::GEMINI_2_0_FLASH,
  )
    client.transcription(model)
  end

  def self.azure_model(
    client : Crig::Providers::Azure::Client,
    model : String = "whisper",
  )
    client.transcription(model)
  end

  def self.groq_model(
    client : Crig::Providers::Groq::Client,
    model : String = Crig::Providers::Groq::WHISPER_LARGE_V3,
  )
    client.transcription(model)
  end

  def self.huggingface_model(
    client : Crig::Providers::OpenAI::CompletionsClient,
    model : String = "whisper-large-v3",
  )
    client.transcription(model)
  end

  def self.mistral_model(
    client : Crig::Providers::Mistral::Client,
    model : String = Crig::Providers::Mistral::VOXTRAL_MINI,
  )
    client.transcription(model)
  end

  # The builder names no model (upstream `TranscriptionRequestBuilder::new`), so
  # the request is built first and handed to the model.
  def self.transcribe(model, file_path : String) : String
    request = Crig::TranscriptionRequestBuilder.new(Bytes.empty).load_file(file_path).build
    model.call(request).text
  end
end
