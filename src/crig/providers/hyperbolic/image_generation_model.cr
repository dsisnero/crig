module Crig
  module Providers
    module Hyperbolic
      # Compatibility adapter for the existing image builder. Execution is the
      # v0.43 wire/driver path (upstream `hyperbolic` is an `openai_vendor!`,
      # so its images are the shared `Images` wire on the HYPERBOLIC dialect:
      # `model_name` instead of `model`, and an `images` envelope);
      # the legacy contract remains until every provider and the shared
      # builders migrate (Phase 11).
      struct ImageGenerationModel
        include Crig::ImageGenerationModel

        getter client : Client
        getter model : String

        def initialize(@client : Client, @model : String)
        end

        def self.make(client : Client, model : String) : self
          new(client, model)
        end

        def self.with_model(client : Client, model : String) : self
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
