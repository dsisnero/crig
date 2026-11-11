module Crig::Providers::Venice
  # Compatibility adapter for the existing image builder. Execution is the
  # v0.43 wire/driver path (upstream `venice` is an `openai_vendor!`, so its
  # images are the shared `Images` wire on the VENICE dialect: `/image/generate`
  # with `width`/`height`, answered by bare base64 payloads in `images`); the
  # legacy contract remains until every provider and the shared builders
  # migrate (Phase 11).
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
