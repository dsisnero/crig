module Crig::Providers::VoyageAI
  struct RerankModel
    include Crig::RerankModel

    MAX_DOCUMENTS = 1000

    getter client : Client
    getter model : String
    getter top_k_value : Int32?
    getter? return_documents : Bool
    getter truncation_value : Bool?

    def initialize(@client : Client, @model : String, @top_k_value : Int32? = nil, @return_documents : Bool = false, @truncation_value : Bool? = nil)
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

    def rerank(query : String, documents : Array(String)) : Crig::RerankResponse
      body = request_body(query, documents)
      response = @client.post_json("/rerank", body.to_json)
      text = response.body
      raise Crig::RerankError.from_http_response(response.status_code, text, response.headers) unless response.success?

      envelope = ApiResponse(RerankApiResponse).from_json_value(JSON.parse(text)) { |value| RerankApiResponse.from_json(value.to_json) }
      if error = envelope.error
        raise Crig::RerankError.from_http_response(response.status_code, text, response.headers)
      end
      parsed = envelope.ok || raise Crig::RerankError.response_error("VoyageAI response did not include a success payload")
      results = parsed.data.map { |data| Crig::RerankResult.new(data.index, data.relevance_score, data.document) }
      tokens = parsed.usage.total_tokens
      Crig::RerankResponse.new(results, parsed.model, Crig::Completion::Usage.new(input_tokens: tokens, total_tokens: tokens))
    end

    private def request_body(query : String, documents : Array(String)) : JSON::Any
      Crig::Providers::OpenAI.build_json_any do |json|
        json.object do
          json.field "query", query
          json.field "documents" { json.array { documents.each { |document| json.string(document) } } }
          json.field "model", @model
          json.field "top_k", @top_k_value unless @top_k_value.nil?
          json.field "return_documents", @return_documents
          json.field "truncation", @truncation_value unless @truncation_value.nil?
        end
      end
    end
  end

  struct Client
    def rerank_model(model : String) : RerankModel
      RerankModel.new(self, model)
    end
  end
end
