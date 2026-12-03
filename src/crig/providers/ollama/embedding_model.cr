module Crig::Providers::Ollama
  struct EmbeddingModel
    include Crig::Embeddings::EmbeddingModel

    MAX_DOCUMENTS = 1024

    getter client : Client
    getter model : String
    getter ndims : Int32

    def initialize(@client : Client, @model : String, @ndims : Int32)
    end

    def self.make(client : Client, model : String, dims : Int32? = nil) : self
      new(client, model, dims || Ollama.model_dimensions_from_identifier(model) || 0)
    end

    def max_documents : Int32
      MAX_DOCUMENTS
    end

    def embed_texts(texts : Enumerable(String)) : Array(Crig::Embeddings::Embedding)
      documents = texts.to_a
      payload = Crig::Providers::OpenAI.build_json_any do |json|
        json.object do
          json.field "model", @model
          json.field "input" do
            json.array do
              documents.each { |document| json.string(document) }
            end
          end
        end
      end

      response = @client.post_json("/api/embed", payload.to_json)
      body = response.body
      raise Crig::Embeddings::EmbeddingError.from_http_response(response.status_code, body, response.headers) if response.status_code >= 400

      parsed = JSON.parse(body)
      result = ApiResponse(EmbeddingResponse).from_json_value(parsed) { |value| EmbeddingResponse.from_json(value.to_json) }
      if error = result.error
        raise Crig::Embeddings::EmbeddingError.new(error.message)
      end

      embedding_response = result.ok || raise Crig::Embeddings::EmbeddingError.new("Ollama response did not include a success payload")
      raise Crig::Embeddings::EmbeddingError.new("Number of returned embeddings does not match input") unless embedding_response.embeddings.size == documents.size

      embedding_response.embeddings.zip(documents).map do |vec, document|
        Crig::Embeddings::Embedding.new(document, vec)
      end
    end
  end
end
