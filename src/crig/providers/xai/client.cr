module Crig::Providers::XAI
  # Pinned xai/mod.rs::openai_vendor!: constructors on the shared client.
  PROVIDER_NAME = Crig::Providers::OpenAI::Wire::Dialects::XAI.name

  def self.new(api_key : String | Crig::Wire::Secret) : Crig::Providers::OpenAI::CompletionsClient
    Crig::Providers::OpenAI::OpenAIConfig.with_key(Crig::Providers::OpenAI::Wire::Dialects::XAI, api_key).client
  end

  def self.from_env : Crig::Providers::OpenAI::CompletionsClient
    Crig::Providers::OpenAI::OpenAIConfig.from_env_with(Crig::Providers::OpenAI::Wire::Dialects::XAI).client
  end
end
