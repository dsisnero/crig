module Crig
  module Providers
    module HuggingFace
      WHISPER_LARGE_V3       = "openai/whisper-large-v3"
      WHISPER_LARGE_V3_TURBO = "openai/whisper-large-v3-turbo"
      WHISPER_SMALL          = "openai/whisper-small"

      # Compatibility adapter for the existing transcription builder. Execution
      # is the v0.43 wire/driver path (upstream `huggingface` is an
      # `openai_vendor!`, so its transcription is the shared `Transcriptions`
      # wire on the HUGGINGFACE dialect); the legacy contract remains until
      # every provider and the shared builders migrate (Phase 11).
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
    end
  end
end
