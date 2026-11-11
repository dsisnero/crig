module Crig
  module Providers
    module Gemini
      TRANSCRIPTION_PREAMBLE = "Translate the provided audio exactly. Do not add additional information."

      # Compatibility adapter for the existing transcription builder. Execution
      # is the v0.43 wire/driver path (upstream
      # `providers::gemini::transcription`, a wire of Gemini's own rather than
      # the OpenAI-shaped one); the legacy contract remains until every
      # provider and the shared builders migrate (Phase 11).
      struct TranscriptionModel
        include Crig::TranscriptionModel

        getter client : Client
        getter model : String

        def initialize(@client : Client, @model : String)
        end

        def self.make(client : Client, model : String) : self
          new(client, model)
        end

        def transcription_request : Crig::TranscriptionRequestBuilder
          Crig::TranscriptionRequestBuilder.new(self)
        end

        def transcription(request : Crig::TranscriptionRequest) : Crig::TranscriptionResponse
          @client.transcription(@model).call(request)
        end
      end

      struct Client
        include Crig::TranscriptionClient(Crig::Providers::Gemini::TranscriptionModel)

        def transcription_model(model : String) : Crig::Providers::Gemini::TranscriptionModel
          Crig::Providers::Gemini::TranscriptionModel.make(self, model)
        end
      end
    end
  end
end
