require "./capabilities"
require "./mode"
require "../telemetry/gen_ai_operation"

module Crig
  module Wire
    # What a wire says about itself: plain data, read before every call
    # (upstream #2538).
    struct Descriptor
      # The provider descriptor name (`"anthropic"`), as records and telemetry
      # name it.
      getter name : String
      # The model id the wire addresses, for telemetry. `nil` for operations
      # that address no model.
      getter model : String?
      # What a runtime accounts for.
      getter capabilities : Capabilities
      # The telemetry operation for a call in each mode, when the endpoint has
      # a canonical name of its own (Gemini `generate_content`).
      getter telemetry : Proc(Mode, Crig::Telemetry::GenAiOperation)?

      def initialize(
        @name : String,
        @model : String? = nil,
        @capabilities : Capabilities = Capabilities.new,
        @telemetry : Proc(Mode, Crig::Telemetry::GenAiOperation)? = nil,
      )
      end

      # The model id the wire addresses, when it addresses one.
      def model(model : String?) : self
        Descriptor.new(@name, model, @capabilities, @telemetry)
      end

      # What a runtime accounts for.
      def capabilities(capabilities : Capabilities) : self
        Descriptor.new(@name, @model, capabilities, @telemetry)
      end

      # The endpoint's own telemetry operation for each mode.
      def telemetry(telemetry : Proc(Mode, Crig::Telemetry::GenAiOperation)) : self
        Descriptor.new(@name, @model, @capabilities, telemetry)
      end
    end
  end
end
