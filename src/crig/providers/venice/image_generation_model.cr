module Crig::Providers::Venice
  struct ImageGenerationModel
    include Crig::ImageGenerationModel

    getter client : Client
    getter model : String

    def initialize(@client : Client, @model : String)
    end

    def image_generation_request : Crig::ImageGenerationRequestBuilder
      Crig::ImageGenerationRequestBuilder.new(self)
    end

    def image_generation(request : Crig::ImageGenerationRequest) : Crig::ImageGenerationResponse(ImageGenerationResponse)
      body = ImageGenerationRequest.new(request.prompt, request.width, request.height, request.additional_params).to_json_value(@model).to_json
      response = @client.post_json("/image/generate", body)
      text = response.body
      raise Crig::ImageGenerationError.from_http_response(response.status_code, text, response.headers) unless 200 <= response.status_code < 300
      ImageGenerationResponse.from_json_value(JSON.parse(text)).to_crig_response
    end
  end
end
