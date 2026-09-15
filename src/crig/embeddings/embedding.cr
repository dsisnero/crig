module Crig
  module Embeddings
    class EmbeddingError < Exception
      enum Kind
        HttpError
        JsonError
        UrlError
        DocumentError
        ResponseError
        UnsupportedParameter
        InvalidParameterValue
        UnsupportedResponseEncoding
        MissingUsage
        ProviderError
        ProviderResponse
        Other
      end

      getter kind : Kind
      getter source_error : Exception?
      getter detail : String?
      getter provider_response : ProviderResponseError?
      getter provider : String?
      getter parameter : String?
      getter requirement : String?
      getter encoding_format : String?

      def initialize(
        @kind : Kind = Kind::Other,
        message : String? = nil,
        @source_error : Exception? = nil,
        @detail : String? = nil,
        @provider_response : ProviderResponseError? = nil,
        @provider : String? = nil,
        @parameter : String? = nil,
        @requirement : String? = nil,
        @encoding_format : String? = nil,
      )
        super(message || build_message)
      end

      def initialize(message : String)
        @kind = Kind::Other
        @source_error = nil
        @detail = message
        @provider_response = nil
        @provider = nil
        @parameter = nil
        @requirement = nil
        @encoding_format = nil
        super(message)
      end

      def self.http_error(error : Exception) : self
        new(Kind::HttpError, source_error: error)
      end

      def self.json_error(error : Exception) : self
        new(Kind::JsonError, source_error: error)
      end

      def self.url_error(error : Exception) : self
        new(Kind::UrlError, source_error: error)
      end

      def self.document_error(error : Exception) : self
        new(Kind::DocumentError, source_error: error)
      end

      def self.response_error(detail : String) : self
        new(Kind::ResponseError, detail: detail)
      end

      def self.provider_error(detail : String) : self
        new(Kind::ProviderError, detail: detail)
      end

      def self.unsupported_parameter(provider : String, parameter : String) : self
        new(Kind::UnsupportedParameter, provider: provider, parameter: parameter)
      end

      def self.invalid_parameter_value(provider : String, parameter : String, requirement : String) : self
        new(Kind::InvalidParameterValue, provider: provider, parameter: parameter, requirement: requirement)
      end

      def self.unsupported_response_encoding(provider : String, encoding_format : String) : self
        new(Kind::UnsupportedResponseEncoding, provider: provider, encoding_format: encoding_format)
      end

      def self.missing_usage(provider : String) : self
        new(Kind::MissingUsage, provider: provider)
      end

      def self.from_http_response(status : Int32, body : String, headers : HTTP::Headers? = nil) : self
        pr = ProviderResponseError.new(status: status, body: body, headers: headers)
        if 200 <= status && status < 300
          new(Kind::ProviderResponse, message: "ProviderResponseError", provider_response: pr)
        else
          new(Kind::HttpError, detail: "#{status} #{body}", provider_response: pr)
        end
      end

      def self.from_http_response_with_request_id(status : Int32, body : String, provider_request_id : String?) : self
        pr = ProviderResponseError.new(status: status, body: body)
          .with_provider_request_id(provider_request_id)
        new(Kind::ProviderResponse, message: "ProviderResponseError: #{pr}", provider_response: pr)
      end

      def self.from_provider_body(body : String) : self
        new(Kind::ProviderResponse, provider_response: ProviderResponseError.without_status(body))
      end

      def with_response_headers(headers : HTTP::Headers?) : self
        return self unless response = @provider_response

        captured = response.with_headers(headers)
        return self if captured.same?(response)

        EmbeddingError.new(
          @kind,
          message: message,
          source_error: @source_error,
          detail: @detail,
          provider_response: captured,
          provider: @provider,
          parameter: @parameter,
          requirement: @requirement,
          encoding_format: @encoding_format,
        )
      end

      include Crig::ProviderResponseHelpers

      def provider_response_body : String?
        if @kind.http_error? || @kind.provider_response?
          @provider_response.try(&.body)
        end
      end

      def provider_response_status : Int32?
        if @kind.http_error? || @kind.provider_response?
          @provider_response.try(&.status)
        end
      end

      def provider_response_headers : HTTP::Headers?
        @provider_response.try(&.headers)
      end

      def provider_request_id : String?
        @provider_response.try(&.provider_request_id)
      end

      private def build_message : String
        case @kind
        when Kind::HttpError
          "HttpError: #{source_message}"
        when Kind::JsonError
          "JsonError: #{source_message}"
        when Kind::UrlError
          "UrlError: #{source_message}"
        when Kind::DocumentError
          "DocumentError: #{source_message}"
        when Kind::ResponseError
          "ResponseError: #{@detail}"
        when Kind::UnsupportedParameter
          "#{@provider} embeddings do not support the `#{@parameter}` parameter"
        when Kind::InvalidParameterValue
          "#{@provider} embeddings require `#{@parameter}` #{@requirement}"
        when Kind::UnsupportedResponseEncoding
          "Rig cannot decode #{@provider} embedding responses encoded as `#{@encoding_format}`"
        when Kind::MissingUsage
          "#{@provider} embedding response omitted required usage"
        when Kind::ProviderError
          "ProviderError: #{@detail}"
        else
          @detail || source_message
        end
      end

      private def source_message : String
        @source_error.try(&.message) || @source_error.to_s
      end
    end

    struct Embedding
      include JSON::Serializable

      getter document : String
      getter vec : Array(Float64)

      def initialize(@document : String = "", @vec : Array(Float64) = [] of Float64)
      end

      def ==(other : self) : Bool
        @document == other.document
      end
    end

    struct EmbeddingResponse
      getter embeddings : Array(Embedding)
      getter usage : Crig::Completion::Usage

      def initialize(
        @embeddings : Array(Embedding),
        @usage : Crig::Completion::Usage = Crig::Completion::Usage.new,
      )
      end
    end

    module EmbeddingModel
      abstract def max_documents : Int32
      abstract def ndims : Int32
      abstract def embed_texts(texts : Enumerable(String)) : Array(Embedding)

      def embed_text(text : String) : Embedding
        embed_texts([text]).first? || raise EmbeddingError.new("There should be at least one embedding")
      end

      def embed_texts_with_usage(texts : Enumerable(String)) : EmbeddingResponse
        embeddings = embed_texts(texts)
        EmbeddingResponse.new(embeddings, Crig::Completion::Usage.new)
      end

      def embed_text_with_usage(text : String) : EmbeddingResponse
        response = embed_texts_with_usage([text])
        if response.embeddings.empty?
          raise EmbeddingError.new("embedding provider returned an empty response")
        end
        response
      end
    end

    module EmbeddingModelDyn
      abstract def max_documents : Int32
      abstract def ndims : Int32
      abstract def embed_text(text : String) : Embedding
      abstract def embed_texts(texts : Array(String)) : Array(Embedding)
      abstract def embed_texts_with_usage(texts : Array(String)) : EmbeddingResponse
    end

    module ImageEmbeddingModel
      abstract def max_documents : Int32
      abstract def ndims : Int32
      abstract def embed_images(images : Enumerable(Bytes)) : Array(Embedding)

      def embed_image(bytes : Bytes) : Embedding
        embed_images([bytes]).first? || raise EmbeddingError.new("There should be at least one embedding")
      end
    end
  end
end
