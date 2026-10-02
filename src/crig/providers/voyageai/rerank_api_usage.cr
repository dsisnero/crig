module Crig::Providers::VoyageAI
  struct RerankApiUsage
    include JSON::Serializable

    getter total_tokens : Int64

    def initialize(@total_tokens : Int64)
    end
  end
end
