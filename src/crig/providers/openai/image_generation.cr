require "base64"

module Crig
  module Providers
    module OpenAI
      DALL_E_2      = "dall-e-2"
      DALL_E_3      = "dall-e-3"
      GPT_IMAGE_1   = "gpt-image-1"
      GPT_IMAGE_1_5 = "gpt-image-1.5"
      GPT_IMAGE_2   = "gpt-image-2"

      struct ImageGenerationData
        include JSON::Serializable

        @[JSON::Field(key: "b64_json")]
        getter b64_json : String

        def initialize(@b64_json : String)
        end
      end

      struct ImageGenerationResponse
        include JSON::Serializable

        getter created : Int32
        getter data : Array(ImageGenerationData)

        def initialize(@created : Int32, @data : Array(ImageGenerationData))
        end

        def to_crig_response : Crig::ImageGenerationResponse
          image = Base64.decode(data.first.b64_json)
          Crig::ImageGenerationResponse.new(image, raw: JSON.parse(to_json))
        end
      end
    end
  end
end

require "./image_generation_model"
