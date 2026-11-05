require "./gemini/client"
require "./gemini/completion"
require "./gemini/streaming"
require "./gemini/embedding"
require "./gemini/interactions_api"
require "./gemini/transcription"
require "./gemini/model_listing"
require "./gemini/image_generation"
require "./gemini/cached_content"
require "./gemini/verify_wire"

module Crig
  module Providers
    module Gemini
      # The service that issues Gemini reasoning (upstream #2580): the provider
      # name a decoded thought part is sealed to, and the only issuer a request
      # here replays.
      ISSUER = "gemini"
    end
  end
end
