require "json"
require "./completion"
require "./wasm_compat"
require "./operation/stamp"

module Crig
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

  struct AudioGenerationRequest
    getter text : String
    getter voice : String
    getter speed : Float32
    getter additional_params : JSON::Any?

    def initialize(@text : String, @voice : String, @speed : Float32, @additional_params : JSON::Any? = nil)
    end
  end

  # The request builder upstream declares (`audio_generation.rs`): a request
  # over the text and its voice. The model is not part of it — a caller builds
  # the request and hands it to the model's `call`.
  struct AudioGenerationRequestBuilder
    getter text_value : String
    getter voice_value : String
    getter speed_value : Float32
    getter additional_params_value : JSON::Any?

    def initialize(
      @text_value : String,
      @voice_value : String,
      @speed_value : Float32 = 1.0_f32,
      @additional_params_value : JSON::Any? = nil,
    )
    end

    def text(text : String) : self
      self.class.new(text, @voice_value, @speed_value, @additional_params_value)
    end

    def voice(voice : String) : self
      self.class.new(@text_value, voice, @speed_value, @additional_params_value)
    end

    def speed(speed : Float32) : self
      self.class.new(@text_value, @voice_value, speed, @additional_params_value)
    end

    # Merges provider-specific parameters over earlier ones, key by key
    # (upstream #2583).
    def additional_params(params : JSON::Any) : self
      merged = @additional_params_value ? Crig::JSONUtils.merge(@additional_params_value.as(JSON::Any), params) : params
      self.class.new(@text_value, @voice_value, @speed_value, merged)
    end

    # Replaces the whole parameter object; `nil` clears it.
    def additional_params_opt(params : JSON::Any?) : self
      self.class.new(@text_value, @voice_value, @speed_value, params)
    end

    def build : AudioGenerationRequest
      AudioGenerationRequest.new(@text_value, @voice_value, @speed_value, @additional_params_value)
    end
  end
end
