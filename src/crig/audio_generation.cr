require "json"
require "./completion"
require "./wasm_compat"
require "./operation/stamp"

module Crig
  class AudioGenerationError < Exception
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

      AudioGenerationError.new(message || "", @kind, @source_error, captured)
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

  module AudioGeneration
    abstract def audio_generation(text : String, voice : String) : AudioGenerationRequestBuilder
  end

  # Generated audio and the provider metadata the driver records on it
  # (upstream `audio_generation::AudioGenerationResponse`): the bytes, the usage
  # the provider reported, the provider that produced it, the transport request
  # id and the reply document.
  class AudioGenerationResponse
    include Crig::Operation::Stamp

    getter audio : Bytes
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
      @audio : Bytes,
      @usage : Completion::Usage = Completion::Usage.new,
      @provider : String = "",
      @model : String? = nil,
      @response_id : String? = nil,
      @provider_request_id : String? = nil,
      @raw : JSON::Any = JSON::Any.new(nil),
    )
    end
  end

  module AudioGenerationModel
    include Crig::WasmCompatSend
    include Crig::WasmCompatSync

    abstract def audio_generation(request : AudioGenerationRequest)
    abstract def audio_generation_request : AudioGenerationRequestBuilder

    def audio_generation_async(request : AudioGenerationRequest)
      Crig::Concurrency.run do
        (audio_generation(request)).as(AudioGenerationResponse)
      end
    end
  end

  module AudioGenerationModelDyn
    abstract def audio_generation(request : AudioGenerationRequest)
    abstract def audio_generation_request : AudioGenerationRequestBuilder

    def audio_generation_async(request : AudioGenerationRequest)
      Crig::Concurrency.run do
        (audio_generation(request)).as(AudioGenerationResponse)
      end
    end
  end

  struct AudioGenerationRequest
    getter text : String
    getter voice : String
    getter speed : Float32
    getter additional_params : JSON::Any?

    def initialize(@text : String, @voice : String, @speed : Float32, @additional_params : JSON::Any? = nil)
    end
  end

  struct AudioGenerationRequestBuilder
    getter model : AudioGenerationModel
    getter text_value : String
    getter voice_value : String
    getter speed_value : Float32
    getter additional_params_value : JSON::Any?

    def initialize(
      @model : AudioGenerationModel,
      @text_value : String = "",
      @voice_value : String = "",
      @speed_value : Float32 = 1.0_f32,
      @additional_params_value : JSON::Any? = nil,
    )
    end

    def text(text : String) : self
      self.class.new(@model, text, @voice_value, @speed_value, @additional_params_value)
    end

    def voice(voice : String) : self
      self.class.new(@model, @text_value, voice, @speed_value, @additional_params_value)
    end

    def speed(speed : Float32) : self
      self.class.new(@model, @text_value, @voice_value, speed, @additional_params_value)
    end

    # Merges provider-specific parameters over earlier ones, key by key
    # (upstream #2583).
    def additional_params(params : JSON::Any) : self
      merged = @additional_params_value ? Crig::JSONUtils.merge(@additional_params_value.as(JSON::Any), params) : params
      self.class.new(@model, @text_value, @voice_value, @speed_value, merged)
    end

    # Replaces the whole parameter object; `nil` clears it.
    def additional_params_opt(params : JSON::Any?) : self
      self.class.new(@model, @text_value, @voice_value, @speed_value, params)
    end

    def build : AudioGenerationRequest
      AudioGenerationRequest.new(@text_value, @voice_value, @speed_value, @additional_params_value)
    end

    def send
      @model.audio_generation(build)
    end

    def send_async
      @model.audio_generation_async(build)
    end
  end
end
