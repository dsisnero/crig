module Crig
  module Providers
    module HuggingFace
      Flux1            = "black-forest-labs/FLUX.1-dev"
      Kolors           = "Kwai-Kolors/Kolors"
      StableDiffusion3 = "stabilityai/stable-diffusion-3-medium-diffusers"

      struct ImageGenerationResponse
        getter data : Bytes

        def initialize(@data : Bytes)
        end

        # A byte-only reply has no document to keep.
        def to_crig_response : Crig::ImageGenerationResponse
          Crig::ImageGenerationResponse.new(@data)
        end
      end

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

        def image_generation(request : Crig::ImageGenerationRequest)
          # `model_is_modality_path`, as for transcription: only the router's
          # own inference backend serves the endpoint.
          unless @client.subprovider.serves_model_routed_endpoints?
            raise Crig::ImageGenerationError.new("image generation endpoint is not supported yet for #{@client.subprovider}")
          end
          payload = Crig::Providers::OpenAI.build_json_any do |json|
            json.object do
              json.field "inputs", request.prompt
              json.field "parameters" do
                json.object do
                  json.field "width", request.width
                  json.field "height", request.height
                end
              end
            end
          end

          response = @client.post_json("/#{@model}", payload.to_json, "application/octet-stream")
          body = response.body
          raise Crig::ImageGenerationError.from_http_response(response.status_code, body, response.headers) if response.status_code >= 400

          ImageGenerationResponse.new(body.to_slice).to_crig_response
        end
      end
    end
  end
end
