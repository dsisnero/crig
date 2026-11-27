require "./api"
require "./fingerprint"

module Crig::Completion
  # The requested route and optional response/context metadata of a turn.
  struct Origin
    include JSON::Serializable

    getter api : Api
    getter provider : String
    getter model : String
    property response_model : String?
    property response_id : String?
    property context : Fingerprint?

    def initialize(api : Api | String, @provider : String, @model : String)
      @api = api.is_a?(Api) ? api : Api.new(api)
    end

    def same_model?(api : Api, provider : String, model : String) : Bool
      @api == api && @provider == provider && @model == model
    end
  end
end
