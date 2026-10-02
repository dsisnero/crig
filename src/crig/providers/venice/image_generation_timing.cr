module Crig::Providers::Venice
  struct ImageGenerationTiming
    getter inference_duration : Float64
    getter inference_preprocessing_time : Float64
    getter inference_queue_time : Float64
    getter total : Float64

    def initialize(@inference_duration : Float64 = 0.0, @inference_preprocessing_time : Float64 = 0.0, @inference_queue_time : Float64 = 0.0, @total : Float64 = 0.0)
    end

    def self.from_json_value(value : JSON::Any) : self
      new(
        value["inference_duration"]?.try(&.as_f?) || 0.0,
        value["inferencePreprocessingTime"]?.try(&.as_f?) || 0.0,
        value["inferenceQueueTime"]?.try(&.as_f?) || 0.0,
        value["total"]?.try(&.as_f?) || 0.0,
      )
    end
  end
end
