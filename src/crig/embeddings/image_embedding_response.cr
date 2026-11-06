require "json"
require "../completion"
require "../operation/stamp"
require "./embedding"

module Crig
  module Embeddings
    # One image-embedding reply (upstream `ImageEmbeddingResponse`, #2538): the
    # vectors, the token usage, and the provider facts the driver writes onto
    # it. Its input is named by a digest rather than text, so the image bytes
    # never travel back in a response.
    struct ImageEmbeddingResponse
      include Crig::Operation::Stamp

      # The embeddings returned by the provider, one per input image, in input
      # order. The image-embedding operation's fold replaces them with the
      # vectors paired against the images the request carried.
      property embeddings : Array(Embedding)
      # Token usage for this request; every counter is `nil` when the provider
      # reported none.
      getter usage : Crig::Completion::Usage
      # Stable descriptor name of the provider that produced this response.
      property provider : String
      # Provider-reported model identifier, when the wire response named one.
      property model : String?
      # Provider-assigned response-scoped identifier, when reported.
      property response_id : String?
      # Transport request identifier from the reply headers, when absent.
      property provider_request_id : String?
      # Provider response payload, or null when no raw payload was attached.
      property raw : JSON::Any

      def initialize(
        @embeddings : Array(Embedding),
        @usage : Crig::Completion::Usage = Crig::Completion::Usage.new,
        @provider : String = "",
        @model : String? = nil,
        @response_id : String? = nil,
        @provider_request_id : String? = nil,
        @raw : JSON::Any = JSON::Any.new(nil),
      )
      end
    end
  end
end
