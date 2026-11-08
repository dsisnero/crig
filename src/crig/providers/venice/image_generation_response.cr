module Crig::Providers::Venice
  struct ImageGenerationResponse
    getter id : String
    getter images : Array(String)
    getter request : JSON::Any?
    getter timing : ImageGenerationTiming?

    def initialize(@id : String, @images : Array(String), @request : JSON::Any? = nil, @timing : ImageGenerationTiming? = nil)
    end

    def self.from_json_value(value : JSON::Any) : self
      hash = value.as_h
      new(hash["id"].as_s, hash["images"].as_a.map(&.as_s), hash["request"]?, hash["timing"]?.try { |timing| ImageGenerationTiming.from_json_value(timing) })
    end

    def to_crig_response : Crig::ImageGenerationResponse
      image = @images.first? || raise Crig::ImageGenerationError.response_error("No image data returned")
      Crig::ImageGenerationResponse.new(Base64.decode(image), raw: to_raw)
    rescue ex : Base64::Error
      raise Crig::ImageGenerationError.response_error("Base64 decode error: #{ex.message}")
    end

    # The provider's document, rebuilt from the fields the client models.
    private def to_raw : JSON::Any
      Crig::Providers::OpenAI.build_json_any do |json|
        json.object do
          json.field "id", @id
          json.field "images" do
            json.array { @images.each { |image| json.string(image) } }
          end
          if request = @request
            json.field("request") { json.raw(request.to_json) }
          end
          if timing = @timing
            json.field "timing" do
              json.object do
                json.field "inference_duration", timing.inference_duration
                json.field "inferencePreprocessingTime", timing.inference_preprocessing_time
                json.field "inferenceQueueTime", timing.inference_queue_time
                json.field "total", timing.total
              end
            end
          end
        end
      end
    end
  end
end
