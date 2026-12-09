require "../embeddings/embedding_response"

module Crig
  module Effect
    # The answer to an embedding request (upstream `effect::EmbedOutputs`, #2538),
    # tagged `modality` with the reply nested under `response`: text embeddings or
    # image embeddings, never both, and one reply type for either (v0.44 retired
    # the separate image reply).
    struct EmbedOutputs
      enum Kind
        Texts
        Images
      end

      getter kind : Kind
      getter texts : Crig::Embeddings::EmbeddingResponse?
      getter images : Crig::Embeddings::EmbeddingResponse?

      def initialize(
        @kind : Kind,
        @texts : Crig::Embeddings::EmbeddingResponse? = nil,
        @images : Crig::Embeddings::EmbeddingResponse? = nil,
      )
      end

      # Text embeddings.
      def self.texts(response : Crig::Embeddings::EmbeddingResponse) : self
        new(Kind::Texts, texts: response)
      end

      # Image embeddings.
      def self.images(response : Crig::Embeddings::EmbeddingResponse) : self
        new(Kind::Images, images: response)
      end

      def to_wire : String
        case @kind
        in .texts?  then "texts"
        in .images? then "images"
        end
      end

      # The fields this answer contributes to `Outcome`'s envelope: the
      # `modality` tag beside its reply (upstream's serde is flattened there, so
      # the two writers agree).
      def write_fields(json : JSON::Builder) : Nil
        json.field "modality", to_wire
        case @kind
        in .texts?
          if texts = @texts
            json.field "response" { texts.to_json(json) }
          end
        in .images?
          if images = @images
            json.field "response" { images.to_json(json) }
          end
        end
      end

      def to_json(json : JSON::Builder) : Nil
        json.object { write_fields(json) }
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        tag = value["modality"]?.try(&.as_s?) || raise "EmbedOutputs requires a modality tag"
        response = value["response"]? || raise "EmbedOutputs requires its response"
        case tag
        when "texts"
          texts(Crig::Embeddings::EmbeddingResponse.from_json(response.to_json))
        when "images"
          images(Crig::Embeddings::EmbeddingResponse.from_json(response.to_json))
        else
          raise Crig::ProviderError.response("Unknown embedding modality: #{tag}")
        end
      end
    end
  end
end
