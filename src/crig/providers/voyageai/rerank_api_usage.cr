module Crig::Providers::VoyageAI
  struct RerankApiUsage
    include JSON::Serializable

    getter total_tokens : UInt64

    def initialize(@total_tokens : UInt64)
    end
  end
end
