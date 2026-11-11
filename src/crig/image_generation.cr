require "json"
require "./completion"
require "./operation/stamp"

module Crig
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

  struct ImageGenerationRequest
    getter prompt : String
    getter width : Int32
    getter height : Int32
    getter additional_params : JSON::Any?

    def initialize(@prompt : String, @width : Int32, @height : Int32, @additional_params : JSON::Any? = nil)
    end
  end

  # The request builder upstream declares (`image_generation.rs`): a request
  # over the prompt alone. The model is not part of it — a caller builds the
  # request and hands it to the model's `call`.
  struct ImageGenerationRequestBuilder
    getter prompt_value : String
    getter width_value : Int32
    getter height_value : Int32
    getter additional_params_value : JSON::Any?

    def initialize(
      @prompt_value : String,
      @width_value : Int32 = 256,
      @height_value : Int32 = 256,
      @additional_params_value : JSON::Any? = nil,
    )
    end

    def prompt(prompt : String) : self
      self.class.new(prompt, @width_value, @height_value, @additional_params_value)
    end

    def width(width : Int32) : self
      self.class.new(@prompt_value, width, @height_value, @additional_params_value)
    end

    def height(height : Int32) : self
      self.class.new(@prompt_value, @width_value, height, @additional_params_value)
    end

    # Merges provider-specific parameters over earlier ones, key by key
    # (upstream #2583).
    def additional_params(params : JSON::Any) : self
      merged = @additional_params_value ? Crig::JSONUtils.merge(@additional_params_value.as(JSON::Any), params) : params
      self.class.new(@prompt_value, @width_value, @height_value, merged)
    end

    # Replaces the whole parameter object; `nil` clears it.
    def additional_params_opt(params : JSON::Any?) : self
      self.class.new(@prompt_value, @width_value, @height_value, params)
    end

    def build : ImageGenerationRequest
      ImageGenerationRequest.new(@prompt_value, @width_value, @height_value, @additional_params_value)
    end
  end
end
