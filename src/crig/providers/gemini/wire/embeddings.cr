require "json"
require "http/client"
require "uri"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/capabilities"
require "../../../wire/mode"
require "../../../wire/decoder"
require "../../../wire/flow"
require "../../../wire/out"
require "../../../operation/embedding"
require "../../internal/embedding_projection"
require "../../../embeddings"
require "../config"
require "../embedding"
require "../../internal/wire"

module Crig
  module Providers
    module Gemini
      module Wire
        # The most documents one `batchEmbedContents` call takes.
        EMBEDDING_MAX_DOCUMENTS = 1024

        # The width a model this build has never heard of asks for (upstream's
        # `unwrap_or(768)`).
        EMBEDDING_FALLBACK_NDIMS = 768

        # Gemini's batch embedding wire (upstream
        # `providers::gemini::embedding::Embeddings`, #2538):
        # `POST /v1beta/models/{model}:batchEmbedContents`, authenticated by the
        # `key` query parameter the GenerateContent family uses, answering one
        # vector per document in request order.
        #
        # The width is resolved here rather than by the caller, because every
        # document in the batch carries `output_dimensionality` unconditionally.
        class Embeddings
          include Crig::Wire::Wire

          alias Op = Crig::Operation::Embedding
          alias Frame = Crig::HttpClient::WireFrame

          include Crig::Wire::Document::Reassembling(Frame)

          # The document this wire's frames rebuild (upstream
          # `Wire::Reassembler`): none, unless the wire's operation has one to
          # rebuild (every completion wire names its own).
          def reassembler : Crig::Wire::Document::Reassemble(Frame)
            Crig::Wire::Document::Unreassembled(Frame).new
          end

          alias Payload = Crig::Wire::Encoded

          # The published widths, upstream `model_default_ndims`.
          MODEL_DEFAULT_NDIMS = {
            EMBEDDING_001 => 3072,
            EMBEDDING_004 => 768,
          }

          # The width `model` publishes, or nil for one this build does not know.
          def self.default_ndims(model : String) : Int32?
            MODEL_DEFAULT_NDIMS[model]?
          end

          # The provider this wire speaks to.
          getter provider : GeminiConfig
          # The embedding model, as the path names it.
          getter model : String
          # The `output_dimensionality` every document in the batch asks for.
          getter ndims : Int32

          # A wire for `model` with the requested width; `ndims` absent means the
          # model's published width, or `768` for a model this build does not
          # know (upstream `Embeddings::new`).
          def initialize(@provider : GeminiConfig, @model : String, ndims : Int32?)
            @ndims = ndims || Embeddings.default_ndims(@model) || EMBEDDING_FALLBACK_NDIMS
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(Gemini::PROVIDER_NAME)
              .model(@model)
              .capabilities(
                Crig::Wire::Capabilities.embedding(EMBEDDING_MAX_DOCUMENTS, @ndims),
              )
          end

          def encode(request : Op::Request, _mode : Crig::Wire::Mode) : Payload
            body = JSON.build do |json|
              json.object do
                json.field "requests" do
                  json.array do
                    request.each do |document|
                      json.object do
                        json.field "model", "models/#{@model}"
                        json.field "content" do
                          json.object do
                            json.field "parts" do
                              json.array do
                                json.object { json.field "text", document }
                              end
                            end
                          end
                        end
                        json.field "output_dimensionality", @ndims
                      end
                    end
                  end
                end
              end
            end

            path = "/v1beta/models/#{@model}:batchEmbedContents"
            http_request = HTTP::Request.new("POST", URI.parse(@provider.uri(path)).request_target)
            http_request.headers["Content-Type"] = "application/json"
            Crig::Wire::Encoded.new(
              http_request,
              Crig::HttpClient::Framing::Whole,
              route: path,
              body: Crig::Wire::Body.new(body.to_slice),
              projection: Crig::Providers::Internal::EmbeddingProjection::PROJECT,
            )
          end

          def decoder : EmbeddingsDecoder
            EmbeddingsDecoder.new
          end
        end

        # The writer an embedding decoder fills (upstream `Out<'id, Embedding>`).
        alias GeminiEmbeddingsOut = Crig::Wire::Out(
          Crig::Operation::Embedding,
          Crig::Wire::Infallible,
          Crig::Embeddings::EmbeddingResponse,
          Crig::Operation::Embedding::Fold,
        )

        # Decodes one `batchEmbedContents` reply (upstream `EmbeddingsDecoder`,
        # #2538): the vectors, without usage or identity — Gemini supplies
        # neither, and the driver attaches the raw body. The document each vector
        # belongs to is not on the wire, so the operation's fold pairs the batch
        # back on by position.
        class EmbeddingsDecoder < Crig::Wire::Decoder(
          Crig::Operation::Embedding,
          Gemini::EmbeddingResponse,
          Crig::HttpClient::WireFrame,
          GeminiEmbeddingsOut,
        )
          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(Gemini::EmbeddingResponse)
            Crig::Providers::Internal::Wire.classify_marker_keyed_frame(frame.as_str, ["embeddings"]) do |json|
              Gemini::EmbeddingResponse.from_json(json)
            end
          end

          def decode(event : Gemini::EmbeddingResponse, writer : GeminiEmbeddingsOut) : Crig::Wire::Flow
            vectors = event.embeddings.map do |embedding|
              Crig::Embeddings::Embedding.new("", embedding.values)
            end

            writer.end(
              Crig::Embeddings::EmbeddingResponse.new(
                vectors,
                Crig::Completion::Usage.new,
                provider: Gemini::PROVIDER_NAME,
              ),
            )
          end
        end
      end
    end
  end
end
