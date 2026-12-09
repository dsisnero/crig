require "json"
require "../completion"
require "../operation/stamp"
require "./embedding"

module Crig
  module Embeddings
    # One embedding reply (upstream `embeddings::EmbeddingResponse`, #2613):
    # the vectors, the token usage, and the provider facts the driver writes
    # onto it. One type answers a text or an image request — v0.44 retired the
    # separate `ImageEmbeddingResponse`, so both modalities read the same reply.
    struct EmbeddingResponse
      include Crig::Operation::Stamp

      # The embeddings returned by the provider, one per input, in input order.
      # The embedding operation's fold replaces them with the vectors paired
      # against the inputs the request carried.
      property embeddings : Array(Embedding)
      # Token usage for this request; every counter is `nil` when the provider
      # reported none.
      getter usage : Crig::Completion::Usage
      # Stable descriptor name of the provider that produced this response, for
      # example `"openai"`. The driver always populates it.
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

      # A reply carrying bare `vectors` in input order, with the provider facts
      # the wire states beside them (upstream's `from_vectors`, which a wire
      # combines with its own fields). The operation's fold pairs each vector
      # with the input it belongs to, since a reply is not trusted to echo its
      # inputs back.
      def self.from_vectors(
        vectors : Enumerable(Array(Float64)),
        usage : Crig::Completion::Usage = Crig::Completion::Usage.new,
        provider : String = "",
        model : String? = nil,
        response_id : String? = nil,
      ) : self
        new(
          vectors.map { |vector| Embedding.new("", vector) }.to_a,
          usage,
          provider,
          model,
          response_id,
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
