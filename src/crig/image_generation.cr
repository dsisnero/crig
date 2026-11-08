require "json"
require "./completion"
require "./operation/stamp"

module Crig
  class ImageGenerationError < Exception
    enum Kind
      HttpError
      JsonError
      RequestError
      ResponseError
      ProviderError
      ProviderResponse
      Other
    end

    getter kind : Kind
    getter source_error : Exception?
    getter provider_response : ProviderResponseError?

    def initialize(message : String, @kind : Kind = Kind::Other, @source_error : Exception? = nil, @provider_response : ProviderResponseError? = nil)
      super(message)
    end

    def self.http_error(error : Exception) : self
      new("HttpError: #{error.message || error.class.name}", Kind::HttpError, error)
    end

    def self.json_error(error : Exception) : self
      new("JsonError: #{error.message || error.class.name}", Kind::JsonError, error)
    end

    def self.request_error(error : Exception) : self
      new("RequestError: #{error.message || error.class.name}", Kind::RequestError, error)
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

      ImageGenerationError.new(message || "", @kind, @source_error, captured)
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
  end

  module ImageGeneration
    abstract def image_generation(prompt : String, size : {Int32, Int32}) : ImageGenerationRequestBuilder
  end

  # A generated image and the provider metadata the driver records on it
  # (upstream `image_generation::ImageGenerationResponse`): the decoded bytes,
  # the usage the provider reported, the provider that produced it, the
  # transport request id and the reply document.
  class ImageGenerationResponse
    include Crig::Operation::Stamp

    getter image : Bytes
    # Provider-reported usage; unreported counters remain nil.
    property usage : Completion::Usage
    # Stable descriptor name of the provider that produced this response.
    property provider : String
    # Provider-reported model identifier, when the reply named one.
    property model : String?
    # Provider-assigned response-scoped identifier, when reported.
    property response_id : String?
    # Transport request id from the reply headers, when reported.
    property provider_request_id : String?
    # The provider's reply document; null for a byte-only reply.
    property raw : JSON::Any

    def initialize(
      @image : Bytes,
      @usage : Completion::Usage = Completion::Usage.new,
      @provider : String = "",
      @model : String? = nil,
      @response_id : String? = nil,
      @provider_request_id : String? = nil,
      @raw : JSON::Any = JSON::Any.new(nil),
    )
    end
  end

  module ImageGenerationModel
    abstract def image_generation(request : ImageGenerationRequest)
    abstract def image_generation_request : ImageGenerationRequestBuilder

    def image_generation_async(request : ImageGenerationRequest)
      Crig::Concurrency.run do
        image_generation(request)
      end
    end
  end

  module ImageGenerationModelDyn
    abstract def image_generation(request : ImageGenerationRequest)
    abstract def image_generation_request : ImageGenerationRequestBuilder

    def image_generation_async(request : ImageGenerationRequest)
      Crig::Concurrency.run do
        image_generation(request)
      end
    end
  end

  struct ImageGenerationRequest
    getter prompt : String
    getter width : Int32
    getter height : Int32
    getter additional_params : JSON::Any?

    def initialize(@prompt : String, @width : Int32, @height : Int32, @additional_params : JSON::Any? = nil)
    end
  end

  struct ImageGenerationRequestBuilder
    getter model : ImageGenerationModel
    getter prompt_value : String
    getter width_value : Int32
    getter height_value : Int32
    getter additional_params_value : JSON::Any?

    def initialize(
      @model : ImageGenerationModel,
      @prompt_value : String = "",
      @width_value : Int32 = 256,
      @height_value : Int32 = 256,
      @additional_params_value : JSON::Any? = nil,
    )
    end

    def prompt(prompt : String) : self
      self.class.new(@model, prompt, @width_value, @height_value, @additional_params_value)
    end

    def width(width : Int32) : self
      self.class.new(@model, @prompt_value, width, @height_value, @additional_params_value)
    end

    def height(height : Int32) : self
      self.class.new(@model, @prompt_value, @width_value, height, @additional_params_value)
    end

    # Merges provider-specific parameters over earlier ones, key by key
    # (upstream #2583).
    def additional_params(params : JSON::Any) : self
      merged = @additional_params_value ? Crig::JSONUtils.merge(@additional_params_value.as(JSON::Any), params) : params
      self.class.new(@model, @prompt_value, @width_value, @height_value, merged)
    end

    # Replaces the whole parameter object; `nil` clears it.
    def additional_params_opt(params : JSON::Any?) : self
      self.class.new(@model, @prompt_value, @width_value, @height_value, params)
    end

    def build : ImageGenerationRequest
      ImageGenerationRequest.new(@prompt_value, @width_value, @height_value, @additional_params_value)
    end

    def send
      @model.image_generation(build)
    end

    def send_async
      @model.image_generation_async(build)
    end
  end
end
