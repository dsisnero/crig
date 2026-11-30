require "./huggingface/completion"
require "./huggingface/image_generation_models"

module Crig::Providers::HuggingFace
  # The pin re-exports these model-card names at the provider root too.
  Flux1            = ImageGenerationModels::Flux1
  Kolors           = ImageGenerationModels::Kolors
  StableDiffusion3 = ImageGenerationModels::StableDiffusion3

  # Pinned providers/huggingface.rs: constructors on the shared router client.
  PROVIDER_NAME = Crig::Providers::OpenAI::Wire::Dialects::HUGGINGFACE.name

  def self.new(api_key : String | Crig::Wire::Secret) : Crig::Providers::OpenAI::CompletionsClient
    Crig::Providers::OpenAI::OpenAIConfig.with_key(Crig::Providers::OpenAI::Wire::Dialects::HUGGINGFACE, api_key).client
  end

  def self.from_env : Crig::Providers::OpenAI::CompletionsClient
    Crig::Providers::OpenAI::OpenAIConfig.from_env_with(Crig::Providers::OpenAI::Wire::Dialects::HUGGINGFACE).client
  end
end
