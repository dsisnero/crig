module Crig
  module Providers
    module XAI
      GROK_IMAGINE_IMAGE     = "grok-imagine-image"
      GROK_IMAGINE_IMAGE_PRO = "grok-imagine-image-pro"

      # Compatibility adapter for the existing image builder. Execution is the
      # v0.43 wire/driver path (upstream `xai` is an `openai_vendor!`, so its
      # images are the shared `Images` wire on the XAI dialect); the legacy
      # contract remains until every provider and the shared builders migrate
      # (Phase 11).
      struct ImageGenerationModel
        include Crig::ImageGenerationModel

        getter client : Client
        getter model : String

        def initialize(@client : Client, @model : String)
        end

        def self.make(client : Client, model : String) : self
          new(client, model)
        end

        def image_generation_request : Crig::ImageGenerationRequestBuilder
          Crig::ImageGenerationRequestBuilder.new(self)
        end

        def image_generation(request : Crig::ImageGenerationRequest) : Crig::ImageGenerationResponse
          @client.image_generation(@model).call(request)
        end
      end
    end
  end
end
