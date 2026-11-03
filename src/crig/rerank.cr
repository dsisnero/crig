require "./operation/stamp"

module Crig
  class RerankError < Exception
    enum Kind
      HttpError
      JsonError
      UrlError
      ResponseError
      ProviderError
      ProviderResponse
    end

    getter kind : Kind
    getter source_error : Exception?
    getter provider_response : ProviderResponseError?

    def initialize(
      message : String,
      @kind : Kind = Kind::ResponseError,
      @source_error : Exception? = nil,
      @provider_response : ProviderResponseError? = nil,
    )
      super(message)
    end

    def self.http_error(error : Exception) : self
      new("HttpError: #{error.message || error.class.name}", Kind::HttpError, source_error: error)
    end

    def self.json_error(error : Exception) : self
      new("JsonError: #{error.message || error.class.name}", Kind::JsonError, source_error: error)
    end

    def self.url_error(error : Exception) : self
      new("UrlError: #{error.message || error.class.name}", Kind::UrlError, source_error: error)
    end

    def self.response_error(message : String) : self
      new("ResponseError: #{message}", Kind::ResponseError)
    end

    def self.provider_error(message : String) : self
      new("ProviderError: #{message}", Kind::ProviderError)
    end

    def self.from_http_response(status : Int32, body : String, headers : HTTP::Headers? = nil) : self
      pr = ProviderResponseError.new(status: status, body: body, headers: headers)
      if 200 <= status && status < 300
        new("ProviderResponseError: #{pr}", Kind::ProviderResponse, provider_response: pr)
      else
        new("HttpError: Invalid status code #{status} #{ProviderResponseError.status_description(status)} with message: #{body}", Kind::HttpError, provider_response: pr)
      end
    end

    def self.from_http_response_with_request_id(status : Int32, body : String, provider_request_id : String?) : self
      pr = ProviderResponseError.new(status: status, body: body)
        .with_provider_request_id(provider_request_id)
      new("ProviderResponseError: #{pr}", Kind::ProviderResponse, provider_response: pr)
    end

    def self.from_provider_body(body : String) : self
      new("ProviderResponseError", Kind::ProviderResponse, provider_response: ProviderResponseError.without_status(body))
    end

    def with_response_headers(headers : HTTP::Headers?) : self
      return self unless response = @provider_response

      captured = response.with_headers(headers)
      return self if captured.same?(response)

      RerankError.new(message || "", @kind, @source_error, captured)
    end

    include ProviderResponseHelpers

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
  end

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
