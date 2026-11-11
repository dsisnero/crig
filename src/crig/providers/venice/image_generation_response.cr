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
  end
end
