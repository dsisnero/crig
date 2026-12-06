require "json"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/capabilities"
require "../../../wire/mode"
require "../../../wire/decoder"
require "../../../wire/operation"
require "../../../wire/flow"
require "../../../operation/embedding"
require "../../internal/embedding_projection"
require "../../../embeddings"
require "../config"
require "../../internal/wire"

module Crig
  module Providers
    module Ollama
      module Wire
        # The most texts `POST /api/embed` accepts in one call.
        EMBED_MAX_DOCUMENTS = 1024

        # One `POST /api/embed` reply (upstream `OllamaEmbeddingResponse`): the
        # vectors, the model that answered, the daemon's timings and the one
        # token counter it reports.
        struct OllamaEmbeddingResponse
          getter model : String
          getter embeddings : Array(Array(Float64))
          getter total_duration : UInt64?
          getter load_duration : UInt64?
          getter prompt_eval_count : UInt64?

          def initialize(
            @model : String,
            @embeddings : Array(Array(Float64)) = [] of Array(Float64),
            @total_duration : UInt64? = nil,
            @load_duration : UInt64? = nil,
            @prompt_eval_count : UInt64? = nil,
          )
          end

          def self.from_json_value(value : JSON::Any) : self
            new(
              value["model"].as_s,
              value["embeddings"].as_a.map do |vector|
                vector.as_a.map(&.as_f)
              end,
              Crig::JSONUtils.lenient_u64(value["total_duration"]?),
              Crig::JSONUtils.lenient_u64(value["load_duration"]?),
              Crig::JSONUtils.lenient_u64(value["prompt_eval_count"]?),
            )
          end
        end

        # The embedding wire: `POST /api/embed` (upstream `Embeddings`, #2538).
        #
        # The width this wire reports comes from the caller or the model's
        # published dimensions; it is metadata and is never sent to the daemon,
        # which decides a vector's width from the model alone.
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

          # The daemon this wire speaks to.
          getter provider : OllamaConfig
          # The model to address.
          getter model : String
          # The width this wire reports. `0` means neither the caller nor the
          # model's published dimensions named one.
          getter ndims : Int32

          def initialize(@provider : OllamaConfig, @model : String, @ndims : Int32)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(Ollama::PROVIDER_NAME)
              .model(@model)
              .capabilities(Crig::Wire::Capabilities.embedding(EMBED_MAX_DOCUMENTS, @ndims))
          end

          def encode(request : Op::Request, _mode : Crig::Wire::Mode) : Payload
            body = JSON.build do |json|
              json.object do
                json.field "model", @model
                json.field "input" do
                  json.array { request.each { |text| json.string(text) } }
                end
              end
            end

            Crig::Wire::Encoded.new(
              @provider.request("POST", "/api/embed"),
              Crig::HttpClient::Framing::Whole,
              route: "/api/embed",
              body: Crig::Wire::Body.new(body.to_slice),
              projection: Crig::Providers::Internal::EmbeddingProjection::PROJECT,
            )
          end

          def decoder : EmbeddingsDecoder
            EmbeddingsDecoder.new
          end
        end

        # The writer an embedding decoder fills (upstream `Out<'id, Embedding>`).
        alias OllamaEmbeddingsOut = Crig::Wire::Out(
          Crig::Operation::Embedding,
          Crig::Wire::Infallible,
          Crig::Embeddings::EmbeddingResponse,
          Crig::Operation::Embedding::Fold,
        )

        # Decodes one `/api/embed` reply (upstream `EmbeddingsDecoder`, #2538):
        # the vectors, which the operation's fold pairs with the texts that were
        # sent, and the daemon's one token count.
        class EmbeddingsDecoder < Crig::Wire::Decoder(
          Crig::Operation::Embedding,
          OllamaEmbeddingResponse,
          Crig::HttpClient::WireFrame,
          OllamaEmbeddingsOut,
        )
          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(OllamaEmbeddingResponse)
            Crig::Providers::Internal::Wire.classify_marker_keyed_frame(frame.as_str, ["embeddings"]) do |json|
              OllamaEmbeddingResponse.from_json_value(JSON.parse(json))
            end
          end

          def decode(event : OllamaEmbeddingResponse, writer : OllamaEmbeddingsOut) : Crig::Wire::Flow
            # Every token of an embedding is input: the daemon reports the
            # counter it counted and nothing else.
            tokens = event.prompt_eval_count
            usage = Crig::Completion::Usage.new(input_tokens: tokens, total_tokens: tokens)
            # The vectors only; `/api/embed` does not echo the texts back, so the
            # fold pairs them with what the request carried.
            vectors = event.embeddings.map do |vector|
              Crig::Embeddings::Embedding.new("", vector)
            end

            writer.end(
              Crig::Embeddings::EmbeddingResponse.new(
                vectors,
                usage,
                provider: Ollama::PROVIDER_NAME,
                model: event.model,
              )
            )
          end
        end
      end
    end
  end
end
