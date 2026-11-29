require "./cohere/config"
require "./cohere/wire/chat"
require "./cohere/wire/chat_document"
require "./cohere/wire/embeddings"
require "./cohere/wire/image_embeddings"
require "./cohere/client"
require "./cohere/completion"
require "./cohere/embedding"
require "./cohere/image_embedding_model"
require "./cohere/streaming"

module Crig
  module Providers
    module Cohere
      # The service that issues Cohere reasoning (upstream #2580): the provider
      # name a decoded thinking block is sealed to, and the only issuer a
      # request here replays.
      ISSUER = "cohere"

      # The provider key its wires report (upstream
      # `providers/cohere/mod.rs::PROVIDER_NAME`): the descriptor name recorded on
      # a normalized response and the typed provider-options key.
      PROVIDER_NAME = "cohere"

      COMMAND                     = "command"
      COMMAND_LIGHT               = "command-light"
      COMMAND_LIGHT_NIGHTLY       = "command-light-nightly"
      COMMAND_NIGHTLY             = "command-nightly"
      COMMAND_R                   = "command-r"
      COMMAND_R_PLUS              = "command-r-plus"
      COMMAND_A_PLUS_05_2026      = "command-a-plus-05-2026"
      COMMAND_A_03_2025           = "command-a-03-2025"
      COMMAND_A_REASONING_08_2025 = "command-a-reasoning-08-2025"
      COMMAND_A_VISION_07_2025    = "command-a-vision-07-2025"
      COMMAND_A_TRANSLATE_08_2025 = "command-a-translate-08-2025"
      COMMAND_R7B_12_2024         = "command-r7b-12-2024"
      COMMAND_R_PLUS_08_2024      = "command-r-plus-08-2024"
      COMMAND_R_08_2024           = "command-r-08-2024"
      EMBED_V4                    = "embed-v4.0"
      EMBED_ENGLISH_V3            = "embed-english-v3.0"
      EMBED_ENGLISH_LIGHT_V3      = "embed-english-light-v3.0"
      EMBED_MULTILINGUAL_V3       = "embed-multilingual-v3.0"
      EMBED_MULTILINGUAL_LIGHT_V3 = "embed-multilingual-light-v3.0"

      def self.model_dimensions_from_identifier(model : String) : Int32?
        case model
        when EMBED_V4
          1536
        when EMBED_ENGLISH_V3, EMBED_MULTILINGUAL_V3
          1024
        when EMBED_ENGLISH_LIGHT_V3, EMBED_MULTILINGUAL_LIGHT_V3
          384
        end
      end
    end
  end
end

require "./cohere/reads_images"
