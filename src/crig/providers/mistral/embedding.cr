module Crig
  module Providers
    module Mistral
      MISTRAL_EMBED   = "mistral-embed"
      CODESTRAL_EMBED = "codestral-embed"
      MAX_DOCUMENTS   = 256

      struct EmbeddingData
        include JSON::Serializable

        getter object : String
        getter embedding : Array(Float64)
        getter index : Int32

        def initialize(@object : String, @embedding : Array(Float64), @index : Int32)
        end
      end

      struct EmbeddingResponse
        include JSON::Serializable

        getter id : String
        getter object : String
        getter model : String
        getter usage : Usage
        getter data : Array(EmbeddingData)

        def initialize(@id : String, @object : String, @model : String, @usage : Usage, @data : Array(EmbeddingData))
        end
      end

      struct EmbeddingModel
        include Crig::Embeddings::EmbeddingModel

        getter client : Client
        getter model : String
        getter ndims : Int32
        getter encoding_format : Crig::Providers::OpenAI::EncodingFormat?
        getter user : String?

        def initialize(
          @client : Client,
          @model : String,
          ndims : Int32 = 0,
          @encoding_format : Crig::Providers::OpenAI::EncodingFormat? = nil,
          @user : String? = nil,
        )
          @ndims = ndims == 0 && fixed_width_model? ? 1024 : ndims
        end

        def self.make(client : Client, model : String, dims : Int32? = nil) : self
          new(client, model, dims || 0)
        end

        def self.with_model(client : Client, model : String, ndims : Int32 = 0) : self
          new(client, model, ndims)
        end

        def max_documents : Int32
          MAX_DOCUMENTS
        end

        def encoding_format(encoding_format : Crig::Providers::OpenAI::EncodingFormat) : self
          self.class.new(@client, @model, @ndims, encoding_format, @user)
        end

        def user(user : String) : self
          self.class.new(@client, @model, @ndims, @encoding_format, user)
        end

        # ameba:disable Metrics/CyclomaticComplexity
        def embed_texts(texts : Enumerable(String)) : Array(Crig::Embeddings::Embedding)
          if @encoding_format == Crig::Providers::OpenAI::EncodingFormat::Base64
            raise Crig::Embeddings::EmbeddingError.unsupported_response_encoding("mistral", "base64")
          end
          if @user
            raise Crig::Embeddings::EmbeddingError.unsupported_parameter("mistral", "user")
          end
          if fixed_width_model? && @ndims != 1024
            raise Crig::Embeddings::EmbeddingError.unsupported_parameter("mistral", "dimensions")
          end
          if codestral_model? && @ndims > 3072
            raise Crig::Embeddings::EmbeddingError.invalid_parameter_value(
              "mistral", "dimensions", "to be at most 3072 for Codestral Embed"
            )
          end

          documents = texts.to_a
          payload = Crig::Providers::OpenAI.build_json_any do |json|
            json.object do
              json.field "model", @model
              json.field "input" do
                json.array { documents.each { |document| json.string(document) } }
              end
              if codestral_model? && @ndims > 0
                json.field "output_dimension", @ndims
              end
              if encoding_format = @encoding_format
                json.field "encoding_format", encoding_format.to_wire
              end
            end
          end

          response = @client.post_json("/v1/embeddings", payload.to_json)
          text = response.body
          raise Crig::Embeddings::EmbeddingError.from_http_response(response.status_code, text, response.headers) if response.status_code >= 400

          parsed = JSON.parse(text)
          body = ApiResponse(EmbeddingResponse).from_json_value(parsed) { |value| EmbeddingResponse.from_json(value.to_json) }
          if error = body.error
            raise Crig::Embeddings::EmbeddingError.new(error.message)
          end
          response_body = body.ok || raise Crig::Embeddings::EmbeddingError.new("Mistral embedding response did not include a success payload")
          raise Crig::Embeddings::EmbeddingError.new("Response data length does not match input length") unless response_body.data.size == documents.size

          response_body.data.zip(documents).map do |embedding, document|
            Crig::Embeddings::Embedding.new(document, embedding.embedding)
          end
        end

        private def fixed_width_model? : Bool
          @model == MISTRAL_EMBED || @model == "mistral-embed-2312"
        end

        private def codestral_model? : Bool
          @model == CODESTRAL_EMBED || @model == "codestral-embed-2505"
        end
      end
    end
  end
end
