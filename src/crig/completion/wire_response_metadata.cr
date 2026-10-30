require "json"
require "../completion"

module Crig
  module Completion
    # The two fields a span records about a reply, read off a wire's folded
    # response (upstream `ProvideResponse::get_response_id`/
    # `get_response_model_name`). The legacy typed payloads exposed the same
    # pair through `Telemetry::ProviderResponseExt`; a wire response carries
    # them directly.
    struct WireResponseMetadata
      def initialize(@response : Crig::Completion::CompletionResponse(JSON::Any))
      end

      def get_response_id : String? # ameba:disable Naming/AccessorMethodName
        @response.response_id
      end

      def get_response_model_name : String? # ameba:disable Naming/AccessorMethodName
        @response.model
      end
    end
  end
end
