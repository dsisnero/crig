module Crig::Providers::Venice
  struct AudioGenerationRequest
    getter text : String
    getter voice : String
    getter speed : Float32
    getter additional_params : JSON::Any?

    def initialize(@text : String, @voice : String, @speed : Float32, @additional_params : JSON::Any? = nil)
    end

    def to_json_value(model : String) : JSON::Any
      base = Crig::Providers::OpenAI.build_json_any do |json|
        json.object do
          json.field "model", model
          json.field "input", @text
          json.field "voice", @voice.empty? ? "af_sky" : @voice
          json.field "speed", @speed
        end
      end
      params = @additional_params
      params ? JSON.parse(Crig::Providers::OpenAI.merge_json_hashes(base.as_h, params.as_h).to_json) : base
    end
  end
end
