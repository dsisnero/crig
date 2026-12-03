require "./gemini/config"
require "./gemini/client"
require "./gemini/thought_replay"
require "./gemini/types"
require "./gemini/completion_model"
require "./gemini/completion_client"
require "./gemini/embedding"
require "./gemini/interactions_api"
require "./gemini/model_listing"
require "./gemini/image_generation"
require "./gemini/cached_content"
require "./gemini/wire/embeddings"
require "./gemini/wire/generate_content_frame"
require "./gemini/wire/generate_content_projection"
require "./gemini/wire/generate_content_decoder"
require "./gemini/wire/generate_content"
require "./gemini/wire/cached_contents"
require "./gemini/wire/models"
require "./gemini/verify_wire"
require "./gemini/client_media"
require "./gemini/caching"

module Crig
  module Providers
    module Gemini
      # The provider name every Gemini descriptor reports and every response
      # labels itself with (upstream `completion.rs`'s `PROVIDER_NAME`, #2538).
      # It is the API family, not the brand: `gcp.gemini`.
      PROVIDER_NAME = "gcp.gemini"

      # The variable a Gemini configuration reads its credential from.
      API_KEY_ENV = "GEMINI_API_KEY"

      # The remaining legacy Interactions issuer; retired with that API's native
      # adoption in 6B.5. GenerateContent uses Origin and native-item provenance.
      ISSUER = PROVIDER_NAME
    end
  end
end
