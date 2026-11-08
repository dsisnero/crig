module Crig::Providers::Venice
  struct AudioGenerationModel
    include Crig::AudioGenerationModel

    getter client : Client
    getter model : String

    def initialize(@client : Client, @model : String)
    end

    def audio_generation_request : Crig::AudioGenerationRequestBuilder
      Crig::AudioGenerationRequestBuilder.new(self)
    end

    def audio_generation(request : Crig::AudioGenerationRequest) : Crig::AudioGenerationResponse
      body = AudioGenerationRequest.new(request.text, request.voice, request.speed, request.additional_params).to_json_value(@model).to_json
      response = @client.post_json("/audio/speech", body)
      audio = response.body
      raise Crig::AudioGenerationError.from_http_response(response.status_code, audio, response.headers) unless 200 <= response.status_code < 300
      Crig::AudioGenerationResponse.new(audio.to_slice.dup, raw: JSON::Any.new(audio))
    end
  end
end
