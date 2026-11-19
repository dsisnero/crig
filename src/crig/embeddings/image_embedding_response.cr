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

      # The reply's wire form (upstream's `Serialize`): `model` is written even
      # when absent, the two request ids and a null `raw` are omitted, and the
      # usage reports only the counters the provider sent.
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "embeddings" do
            json.array { @embeddings.each(&.to_json(json)) }
          end
          json.field "usage" { @usage.to_json(json) }
          json.field "provider", @provider
          json.field "model", @model
          if response_id = @response_id
            json.field "response_id", response_id
          end
          if provider_request_id = @provider_request_id
            json.field "provider_request_id", provider_request_id
          end
          unless @raw.raw.nil?
            json.field "raw" { @raw.to_json(json) }
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        embeddings = (value["embeddings"]?.try(&.as_a?) || [] of JSON::Any).map do |entry|
          Embedding.from_json(entry.to_json)
        end
        usage = value["usage"]?.try { |raw| Crig::Completion::Usage.from_json(raw.to_json) } || Crig::Completion::Usage.new
        new(
          embeddings,
          usage: usage,
          provider: value["provider"]?.try(&.as_s?) || "",
          model: value["model"]?.try(&.as_s?),
          response_id: value["response_id"]?.try(&.as_s?),
          provider_request_id: value["provider_request_id"]?.try(&.as_s?),
          raw: value["raw"]? || JSON::Any.new(nil),
        )
      end
    end
  end
end
