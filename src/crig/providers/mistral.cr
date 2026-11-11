module Crig
  module Providers
    module Mistral
      MISTRAL_API_BASE_URL = "https://api.mistral.ai"
    end
  end
end

require "./mistral/client"
require "./mistral/completion"
require "./mistral/embedding"
require "./mistral/transcription"
require "./mistral/model_listing"

module Crig
  module Providers
    module Mistral
      struct Client
        include Crig::CompletionClient(Crig::Providers::Mistral::CompletionModel)
        include Crig::EmbeddingsClient(Crig::Providers::Mistral::EmbeddingModel)
      end
    end
  end
end
