module Crig
  module Providers
    module XAI
      TTS_1 = "tts-1"

      # Compatibility adapter for the existing speech builder. Execution is the
      # v0.43 wire/driver path (upstream `xai` is an `openai_vendor!`, so its
      # speech is the shared `Speech` wire on the XAI dialect); the legacy
      # contract remains until every provider and the shared builders migrate
      # (Phase 11).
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

        def audio_generation(request : Crig::AudioGenerationRequest) : Crig::AudioGenerationResponse
          @client.audio_generation(@model).call(request)
        end
      end
    end
  end
end
