require "json"
require "../rerank_api_response"

module Crig
  module Providers
    module VoyageAI
      module Wire
        # One `/rerank` reply (upstream `RerankReply`, #2538): the ordering
        # Voyage returned, or the error envelope it can answer a **200** with
        # instead — which is still the provider's reply, byte for byte.
        struct RerankReply
          getter ranking : VoyageAI::RerankApiResponse?
          getter failure : String?

          def initialize(
            @ranking : VoyageAI::RerankApiResponse? = nil,
            @failure : String? = nil,
          )
          end

          def self.ranking(reply : VoyageAI::RerankApiResponse) : self
            new(ranking: reply)
          end

          def self.failure(body : String) : self
            new(failure: body)
          end

          # Whether this reply is the provider's error envelope.
          def failure? : Bool
            !@failure.nil?
          end
        end
      end
    end
  end
end
