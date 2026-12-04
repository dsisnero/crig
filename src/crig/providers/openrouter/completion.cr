require "./completion_model"

module Crig
  module Providers
    module OpenRouter
      QWEN_QWQ_32B         = "qwen/qwq-32b"
      CLAUDE_3_7_SONNET    = "anthropic/claude-3.7-sonnet"
      PERPLEXITY_SONAR_PRO = "perplexity/sonar-pro"
      GEMINI_FLASH_2_0     = "google/gemini-2.0-flash-001"

      struct Client
        include Crig::CompletionClient(Crig::Providers::OpenRouter::CompletionModel)
      end
    end
  end
end
