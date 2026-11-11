module Crig
  module Providers
    module OpenRouter
      # Compatibility adapter for the existing request builder. Execution is
      # the v0.43 wire/driver path (upstream `openrouter::audio_generation`, a
      # `Speech` wire on the OPENROUTER dialect); the legacy contract remains
      # until every provider and the shared builders migrate (Phase 11).
      struct AudioGenerationModel
        include Crig::AudioGenerationModel

        getter client : Client
        getter model : String

        def initialize(@client : Client, @model : String)
        end

        def self.make(client : Client, model : String) : self
          new(client, model)
        end

        def audio_generation_request : Crig::AudioGenerationRequestBuilder
          Crig::AudioGenerationRequestBuilder.new(self)
        end

        def audio_generation(text : String, voice : String) : Crig::AudioGenerationRequestBuilder
          audio_generation_request.text(text).voice(voice)
        end

        def audio_generation(request : Crig::AudioGenerationRequest) : Crig::AudioGenerationResponse
          @client.audio_generation(@model).call(request)
        end
      end
    end
  end
end
