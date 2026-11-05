require "./config"
require "./wire/rerank"

module Crig::Providers::VoyageAI
  struct RerankModel
    include Crig::RerankModel

    MAX_DOCUMENTS = Wire::Rerank::MAX_RERANK_DOCUMENTS

    getter client : Client
    getter model : String
    getter top_k_value : Int32?
    getter? return_documents : Bool
    getter truncation_value : Bool?

    def initialize(@client : Client, @model : String, @top_k_value : Int32? = nil, @return_documents : Bool = false, @truncation_value : Bool? = nil)
    end

    # The reranking wire this model drives (upstream `RerankModel`'s wire).
    def wire : Wire::Rerank
      wire = @client.config.rerank(@model).with_return_documents(@return_documents)
      if top_k = @top_k_value
        wire = wire.with_top_k(top_k)
      end
      # `false` is a value the caller set, so only nil is absent.
      truncation = @truncation_value
      wire = wire.with_truncation(truncation) unless truncation.nil?
      wire
    end

    def top_k(value : Int32) : self
      self.class.new(@client, @model, value, @return_documents, @truncation_value)
    end

    def return_documents(value : Bool) : self
      self.class.new(@client, @model, @top_k_value, value, @truncation_value)
    end

    def truncation(value : Bool) : self
      self.class.new(@client, @model, @top_k_value, @return_documents, value)
    end

    def max_documents : Int32
      MAX_DOCUMENTS
    end

    # Order `documents` against `query` (upstream `RerankModel::rerank`): the
    # wire keeps the provider's order and indices, and a failed call is the
    # unified `ProviderError`.
    def rerank(query : String, documents : Array(String)) : Crig::RerankResponse
      Crig::Driver::Model.new(
        wire,
        Crig::Driver::HttpTransport.new(
          Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))
        ),
      ).call(Crig::Operation::RerankRequest.new(query, documents))
    end
  end

  struct Client
    def rerank_model(model : String) : RerankModel
      RerankModel.new(self, model)
    end
  end
end
