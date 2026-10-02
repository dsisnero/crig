module Crig::Providers::VoyageAI
  struct RerankApiData
    include JSON::Serializable

    getter index : Int32
    getter relevance_score : Float64
    getter document : String?

    def initialize(@index : Int32, @relevance_score : Float64, @document : String? = nil)
    end
  end
end
