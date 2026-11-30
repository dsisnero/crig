module Crig::Providers::Mira
  # Pinned providers/mira.rs: by-name constructors for the shared client.
  PROVIDER_NAME = Crig::Providers::OpenAI::Wire::Dialects::MIRA.name

  def self.new(api_key : String | Crig::Wire::Secret) : Crig::Providers::OpenAI::CompletionsClient
    Crig::Providers::OpenAI::OpenAIConfig.with_key(Crig::Providers::OpenAI::Wire::Dialects::MIRA, api_key).client
  end

  def self.from_env : Crig::Providers::OpenAI::CompletionsClient
    Crig::Providers::OpenAI::OpenAIConfig.from_env_with(Crig::Providers::OpenAI::Wire::Dialects::MIRA).client
  end
end
