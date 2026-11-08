require "./wasm_compat"
require "./operation/stamp"

module Crig
  class TranscriptionError < Exception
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

      TranscriptionError.new(message || "", @kind, @source_error, captured)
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

  module Transcription
    abstract def transcription(filename : String, data : Bytes) : TranscriptionRequestBuilder
  end

  # A transcript and the provider metadata the driver records on it
  # (upstream `transcription::TranscriptionResponse`): the text and its usage,
  # the provider that produced it, the transport request id and the reply
  # document, so provider-specific data stays reachable through `raw`.
  class TranscriptionResponse
    include Crig::Operation::Stamp

    getter text : String
    # Provider-reported token usage. Unreported counters remain nil; this field
    # does not contain audio duration.
    property usage : Completion::Usage
    # Stable descriptor name of the provider that produced this response.
    property provider : String
    # Provider-reported model identifier, when the reply named one.
    property model : String?
    # Provider-assigned response-scoped identifier, when reported.
    property response_id : String?
    # Transport request id from the reply headers, when reported.
    property provider_request_id : String?
    # The provider's reply document.
    property raw : JSON::Any

    def initialize(
      @text : String,
      @usage : Completion::Usage = Completion::Usage.new,
      @provider : String = "",
      @model : String? = nil,
      @response_id : String? = nil,
      @provider_request_id : String? = nil,
      @raw : JSON::Any = JSON::Any.new(nil),
    )
    end
  end

  module TranscriptionModel
    include Crig::WasmCompatSend
    include Crig::WasmCompatSync

    abstract def transcription(request : TranscriptionRequest)
    abstract def transcription_request : TranscriptionRequestBuilder

    def transcription_async(request : TranscriptionRequest)
      Crig::Concurrency.run do
        transcription(request)
      end
    end
  end

  module TranscriptionModelDyn
    abstract def transcription(request : TranscriptionRequest)
    abstract def transcription_request : TranscriptionRequestBuilder

    def transcription_async(request : TranscriptionRequest)
      Crig::Concurrency.run do
        transcription(request)
      end
    end
  end

  struct TranscriptionRequest
    getter data : Bytes
    getter filename : String
    getter language : String?
    getter prompt : String?
    getter temperature : Float64?
    getter additional_params : JSON::Any?

    def initialize(
      @data : Bytes,
      @filename : String,
      @language : String? = nil,
      @prompt : String? = nil,
      @temperature : Float64? = nil,
      @additional_params : JSON::Any? = nil,
    )
    end
  end

  struct TranscriptionRequestBuilder
    getter model : TranscriptionModel
    getter data_value : Bytes
    getter filename_value : String?
    getter language_value : String?
    getter prompt_value : String?
    getter temperature_value : Float64?
    getter additional_params_value : JSON::Any?

    def initialize(
      @model : TranscriptionModel,
      @data_value : Bytes = Bytes.empty,
      @filename_value : String? = nil,
      @language_value : String? = nil,
      @prompt_value : String? = nil,
      @temperature_value : Float64? = nil,
      @additional_params_value : JSON::Any? = nil,
    )
    end

    def filename(filename : String?) : self
      self.class.new(@model, @data_value, filename, @language_value, @prompt_value, @temperature_value, @additional_params_value)
    end

    def data(data : Bytes) : self
      self.class.new(@model, data, @filename_value, @language_value, @prompt_value, @temperature_value, @additional_params_value)
    end

    def load_file(path : Path | String) : self
      filename = File.basename(path.to_s)
      data = File.read(path).to_slice.dup
      self.filename(filename).data(data)
    end

    def language(language : String) : self
      self.class.new(@model, @data_value, @filename_value, language, @prompt_value, @temperature_value, @additional_params_value)
    end

    def prompt(prompt : String) : self
      self.class.new(@model, @data_value, @filename_value, @language_value, prompt, @temperature_value, @additional_params_value)
    end

    def temperature(temperature : Float64) : self
      self.class.new(@model, @data_value, @filename_value, @language_value, @prompt_value, temperature, @additional_params_value)
    end

    def additional_params(additional_params : JSON::Any) : self
      merged = @additional_params_value ? Crig::JSONUtils.merge(@additional_params_value.as(JSON::Any), additional_params) : additional_params
      self.class.new(@model, @data_value, @filename_value, @language_value, @prompt_value, @temperature_value, merged)
    end

    def additional_params_opt(additional_params : JSON::Any?) : self
      self.class.new(@model, @data_value, @filename_value, @language_value, @prompt_value, @temperature_value, additional_params)
    end

    # The audio is not validated for format or nonemptiness (upstream #2583).
    def build : TranscriptionRequest
      TranscriptionRequest.new(
        @data_value,
        @filename_value || "file",
        @language_value,
        @prompt_value,
        @temperature_value,
        @additional_params_value,
      )
    end

    def send
      @model.transcription(build)
    end

    def send_async
      @model.transcription_async(build)
    end
  end
end
