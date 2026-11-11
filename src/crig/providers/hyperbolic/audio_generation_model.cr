module Crig
  module Providers
    module Hyperbolic
      # Compatibility adapter for the existing speech builder. Execution is the
      # v0.43 wire/driver path (upstream `hyperbolic` is an `openai_vendor!`,
      # so its speech is the shared `Speech` wire on the HYPERBOLIC dialect):
      # this endpoint is addressed by *language*, so the identifier the caller
      # passes is the language tag, and the audio arrives base64-encoded in a
      # JSON envelope. The legacy contract remains until every provider and the
      # shared builders migrate (Phase 11).
      struct AudioGenerationModel
        include Crig::AudioGenerationModel

        getter client : Client
        getter language : String

        def initialize(@client : Client, @language : String)
        end

        def self.make(client : Client, language : String) : self
          new(client, language)
        end

        def audio_generation_request : Crig::AudioGenerationRequestBuilder
          Crig::AudioGenerationRequestBuilder.new(self)
        end

        def audio_generation(request : Crig::AudioGenerationRequest) : Crig::AudioGenerationResponse
          @client.audio_generation(@language).call(request)
        end
      end
    end
  end
end
