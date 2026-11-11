module Crig
  module Providers
    module Gemini
      # Compatibility adapter for the existing image builder. Execution is the
      # v0.43 wire/driver path (upstream `providers::gemini::image_generation`,
      # a wire of Gemini's own: `generateContent` asked for image output); the
      # legacy contract remains until every provider and the shared builders
      # migrate (Phase 11).
      struct ImageGenerationModel
        include Crig::ImageGenerationModel

        getter client : Client
        getter model : String

        def initialize(@client : Client, @model : String = GEMINI_2_5_FLASH_IMAGE)
        end

        def self.make(client : Client, model : String = GEMINI_2_5_FLASH_IMAGE) : self
          new(client, model)
        end

        def image_generation_request : Crig::ImageGenerationRequestBuilder
          Crig::ImageGenerationRequestBuilder.new(self)
        end

        def image_generation(request : Crig::ImageGenerationRequest) : Crig::ImageGenerationResponse
          @client.image_generation(@model).call(request)
        end
      end

      struct Client
        include Crig::ImageGenerationClient(Crig::Providers::Gemini::ImageGenerationModel)

        def image_generation_model(model : String = GEMINI_2_5_FLASH_IMAGE) : Crig::Providers::Gemini::ImageGenerationModel
          Crig::Providers::Gemini::ImageGenerationModel.make(self, model)
        end
      end
    end
  end
end
