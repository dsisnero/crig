require "./wasm_compat"
require "./operation/stamp"

module Crig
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

  # The request builder upstream declares (`transcription.rs`): a request over
  # the audio alone. The model is not part of it — a caller builds the request
  # and hands it to the model's `call`.
  struct TranscriptionRequestBuilder
    getter data_value : Bytes
    getter filename_value : String?
    getter language_value : String?
    getter prompt_value : String?
    getter temperature_value : Float64?
    getter additional_params_value : JSON::Any?

    def initialize(
      @data_value : Bytes,
      @filename_value : String? = nil,
      @language_value : String? = nil,
      @prompt_value : String? = nil,
      @temperature_value : Float64? = nil,
      @additional_params_value : JSON::Any? = nil,
    )
    end

    def filename(filename : String?) : self
      self.class.new(@data_value, filename, @language_value, @prompt_value, @temperature_value, @additional_params_value)
    end

    def data(data : Bytes) : self
      self.class.new(data, @filename_value, @language_value, @prompt_value, @temperature_value, @additional_params_value)
    end

    def load_file(path : Path | String) : self
      filename = File.basename(path.to_s)
      data = File.read(path).to_slice.dup
      self.filename(filename).data(data)
    end

    def language(language : String) : self
      self.class.new(@data_value, @filename_value, language, @prompt_value, @temperature_value, @additional_params_value)
    end

    def prompt(prompt : String) : self
      self.class.new(@data_value, @filename_value, @language_value, prompt, @temperature_value, @additional_params_value)
    end

    def temperature(temperature : Float64) : self
      self.class.new(@data_value, @filename_value, @language_value, @prompt_value, temperature, @additional_params_value)
    end

    def additional_params(additional_params : JSON::Any) : self
      merged = @additional_params_value ? Crig::JSONUtils.merge(@additional_params_value.as(JSON::Any), additional_params) : additional_params
      self.class.new(@data_value, @filename_value, @language_value, @prompt_value, @temperature_value, merged)
    end

    def additional_params_opt(additional_params : JSON::Any?) : self
      self.class.new(@data_value, @filename_value, @language_value, @prompt_value, @temperature_value, additional_params)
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
  end
end
