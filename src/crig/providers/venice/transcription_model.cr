module Crig
  module Providers
    module Venice
      # Compatibility adapter for the existing transcription builder. Execution
      # is the v0.43 wire/driver path (upstream `venice` is an `openai_vendor!`,
      # so its transcription is the shared `Transcriptions` wire on the VENICE
      # dialect); the legacy contract remains until every provider and the
      # shared builders migrate (Phase 11).
      #
      # Venice used to hand out an `OpenAI::TranscriptionModel` built on an
      # `OpenAI::Client`, so its transcripts reported `provider: "openai"` and
      # took OpenAI's dialect. This adapter keeps the legacy entry point while
      # the execution path — and therefore the reported identity — is Venice's.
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
