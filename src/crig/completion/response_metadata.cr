module Crig
  module Completion
    # Provider-neutral metadata retained when an agent erases a concrete model.
    struct ResponseMetadata
      getter provider : String
      getter raw : JSON::Any
      getter identity : ResponseIdentity
      getter usage : Usage
      getter model : String?
      getter finish_reason : FinishReason?
      getter headers : HTTP::Headers?
      getter raw_body : String?
      getter folded_response : CompletionResponse(JSON::Any)?

      def initialize(
        @provider : String,
        @raw : JSON::Any,
        @identity : ResponseIdentity = ResponseIdentity.new,
        @usage : Usage = Usage.new,
        @model : String? = nil,
        @finish_reason : FinishReason? = nil,
        @headers : HTTP::Headers? = nil,
        @raw_body : String? = nil,
        @folded_response : CompletionResponse(JSON::Any)? = nil,
      )
      end
    end
  end
end
