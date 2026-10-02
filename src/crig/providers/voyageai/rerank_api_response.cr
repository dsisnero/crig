module Crig::Providers::VoyageAI
  struct RerankApiResponse
    include JSON::Serializable

    getter data : Array(RerankApiData)
    getter model : String
    getter usage : RerankApiUsage

    def initialize(@data : Array(RerankApiData), @model : String, @usage : RerankApiUsage)
    end
  end
end
