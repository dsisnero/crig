module Crig::Providers::Venice
  struct ImageGenerationRequest
    getter prompt : String
    getter width : Int32
    getter height : Int32
    getter additional_params : JSON::Any?

    def initialize(@prompt : String, @width : Int32, @height : Int32, @additional_params : JSON::Any? = nil)
    end

    def to_json_value(model : String) : JSON::Any
      base = Crig::Providers::OpenAI.build_json_any do |json|
        json.object do
          json.field "model", model
          json.field "prompt", @prompt
          json.field "width", @width
          json.field "height", @height
        end
      end
      params = @additional_params
      params ? JSON.parse(Crig::Providers::OpenAI.merge_json_hashes(base.as_h, params.as_h).to_json) : base
    end
  end
end
