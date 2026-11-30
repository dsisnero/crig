module Crig::Providers::Moonshot
  GLOBAL_API_BASE_URL          = "https://api.moonshot.ai/v1"
  CHINA_API_BASE_URL           = "https://api.moonshot.cn/v1"
  ANTHROPIC_API_BASE_URL       = "https://api.moonshot.ai/anthropic"
  CHINA_ANTHROPIC_API_BASE_URL = "https://api.moonshot.cn/anthropic"

  KIMI_K3                  = "kimi-k3"
  KIMI_K2_7_CODE           = "kimi-k2.7-code"
  KIMI_K2_7_CODE_HIGHSPEED = "kimi-k2.7-code-highspeed"
  KIMI_K2_6                = "kimi-k2.6"
  PROVIDER_NAME            = "moonshot"

  def self.new(api_key : String | Crig::Wire::Secret) : Crig::Providers::OpenAI::CompletionsClient
    Crig::Providers::OpenAI::OpenAIConfig.with_key(Crig::Providers::OpenAI::Wire::Dialects::MOONSHOT, api_key).client
  end

  def self.from_env : Crig::Providers::OpenAI::CompletionsClient
    Crig::Providers::OpenAI::OpenAIConfig.from_env_with(Crig::Providers::OpenAI::Wire::Dialects::MOONSHOT).client
  end

  def self.anthropic_new(api_key : String | Crig::Wire::Secret) : Crig::Providers::Anthropic::Client
    Crig::Providers::Anthropic::AnthropicConfig.with_key(Crig::Providers::Anthropic::Wire::Dialects::MOONSHOT, api_key).client
  end

  def self.anthropic_from_env : Crig::Providers::Anthropic::Client
    Crig::Providers::Anthropic::AnthropicConfig.from_env_with(Crig::Providers::Anthropic::Wire::Dialects::MOONSHOT).client
  end
end

require "./moonshot/reads_images"
