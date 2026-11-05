require "./operation/stamp"

module Crig
  struct RerankResult
    include JSON::Serializable

    getter index : Int32
    getter document : String?
    getter relevance_score : Float64

    def initialize(@index : Int32, @relevance_score : Float64, @document : String? = nil)
    end
  end

  # Ranked documents and normalized provider metadata (upstream
  # `rerank::RerankResponse`, #2538). Provider-specific data is available
  # through `raw`; the driver writes the provider, the transport request id
  # and the reply document, so a decoder only sets what the provider reported.
  struct RerankResponse
    include Crig::Operation::Stamp

    getter results : Array(RerankResult)
    # Provider-reported model identifier, or nil when omitted.
    property model : String?
    getter usage : Completion::Usage
    # Stable descriptor name of the provider that produced this response.
    property provider : String
    # Provider-assigned response-scoped identifier, when reported.
    property response_id : String?
    # Transport request id from the reply headers, when reported.
    property provider_request_id : String?
    # The provider's reply document.
    property raw : JSON::Any

    def initialize(
      @results : Array(RerankResult),
      @model : String? = nil,
      @usage : Completion::Usage = Completion::Usage.new,
      @provider : String = "",
      @response_id : String? = nil,
      @provider_request_id : String? = nil,
      @raw : JSON::Any = JSON::Any.new(nil),
    )
    end
  end

  module RerankModel
    abstract def rerank(query : String, documents : Array(String)) : RerankResponse
  end
end
