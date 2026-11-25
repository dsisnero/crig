require "http/client"
require "json"
require "uri"
require "../../../embeddings/embedding"
require "../../../embeddings/embedding_response"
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
require "../config"
require "../../internal/wire"

module Crig
  module Providers
    module VoyageAI
      module Wire
        # The most texts `POST /embeddings` embeds in one call.
        MAX_EMBED_DOCUMENTS = 1_024

        # One `/embeddings` reply (upstream `VoyageEmbeddingResponse`): the
        # vectors, the model that produced them, and one token count.
        struct EmbeddingReply
          include JSON::Serializable

          getter object : String?
          getter data : Array(EmbeddingDatum)
          getter model : String
          getter usage : EmbeddingUsage

          def initialize(
            @data : Array(EmbeddingDatum),
            @model : String,
            @usage : EmbeddingUsage = EmbeddingUsage.new,
            @object : String? = nil,
          )
          end
        end

        # One vector of a `/embeddings` reply.
        struct EmbeddingDatum
          include JSON::Serializable

          getter object : String?
          getter embedding : Array(Float64)
          getter index : Int32?

          def initialize(@embedding : Array(Float64), @object : String? = nil, @index : Int32? = nil)
          end
        end

        # An embedding reply's usage: Voyage reports one count, and every token
        # of an embedding is input.
        struct EmbeddingUsage
          include JSON::Serializable

          getter total_tokens : Int32 = 0

          def initialize(@total_tokens : Int32 = 0)
          end

          # The counter as the response reports it.
          def to_usage : Crig::Completion::Usage
            Crig::Completion::Usage.new(
              input_tokens: @total_tokens.to_i64,
              total_tokens: @total_tokens.to_i64,
            )
          end
        end

        # The embedding wire (upstream `providers/voyageai/wire.rs::Embeddings`,
        # #2538, #2548): `POST /embeddings`, carrying the model and the texts
        # plus only the options a caller set.
        #
        # Every option defaults to absent, which is Voyage's own server default:
        # no retrieval prompt, truncation enabled, and the model's default output
        # width.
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

          # The provider this wire speaks to.
          getter provider : VoyageAiConfig
          # The model to address.
          getter model : String
          # The width this wire reports, from the caller or the model's published
          # dimensions. Zero means neither named one.
          getter ndims : Int32
          # Prepends a retrieval prompt to the input text: `"document"` when
          # embedding stored chunks, `"query"` when embedding search queries.
          getter input_type : String?
          # Whether to truncate inputs longer than the model's context. Voyage's
          # server default is `true`.
          getter truncation : Bool?
          # Dimensionality of the returned vectors, when overriding the model's
          # default output dimension.
          getter output_dimension : Int32?

          def initialize(
            @provider : VoyageAiConfig,
            @model : String,
            @ndims : Int32,
            @input_type : String? = nil,
            @truncation : Bool? = nil,
            @output_dimension : Int32? = nil,
          )
          end

          # Prepend Voyage's retrieval prompt for this input's role.
          def with_input_type(input_type : String) : self
            self.class.new(@provider, @model, @ndims, input_type, @truncation, @output_dimension)
          end

          # Set whether overlong inputs are truncated (`true`) or rejected
          # (`false`). `false` is a value: only an unset one is absent.
          def with_truncation(truncation : Bool) : self
            self.class.new(@provider, @model, @ndims, @input_type, truncation, @output_dimension)
          end

          # Ask Voyage for vectors of this width. This is also the width the
          # wire reports to a vector store, so they are set together.
          def with_output_dimension(output_dimension : Int32) : self
            self.class.new(@provider, @model, output_dimension, @input_type, @truncation, output_dimension)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(VoyageAI::PROVIDER_NAME)
              .model(@model)
              .capabilities(Crig::Wire::Capabilities.embedding(MAX_EMBED_DOCUMENTS, @ndims))
          end

          def encode(request : Op::Request, _mode : Crig::Wire::Mode) : Payload
            body = JSON.build do |json|
              json.object do
                json.field "model", @model
                json.field "input" do
                  json.array { request.each { |text| json.string(text) } }
                end
                json.field "input_type", @input_type if @input_type
                json.field "truncation", @truncation unless @truncation.nil?
                json.field "output_dimension", @output_dimension if @output_dimension
              end
            end

            target = URI.parse("#{@provider.base_url}/embeddings").request_target
            http_request = HTTP::Request.new("POST", target)
            http_request.headers["Content-Type"] = "application/json"
            http_request.headers["Authorization"] = "Bearer #{@provider.api_key.expose}"
            Crig::Wire::Encoded.new(
              http_request,
              Crig::HttpClient::Framing::Whole,
              route: "/embeddings",
              body: Crig::Wire::Body.new(body.to_slice),
              projection: Crig::Providers::Internal::EmbeddingProjection::PROJECT,
            )
          end

          def decoder : EmbeddingsDecoder
            EmbeddingsDecoder.new
          end
        end

        # The writer an embedding decoder fills (upstream
        # `Out<'id, Embedding>`).
        alias EmbeddingsOut = Crig::Wire::Out(
          Crig::Operation::Embedding,
          Crig::Wire::Infallible,
          Crig::Embeddings::EmbeddingResponse,
          Crig::Operation::Embedding::Fold,
        )

        # Decodes one `/embeddings` reply (upstream `EmbeddingsDecoder`, #2538):
        # the vectors, which the operation's fold pairs with the texts sent, and
        # the one token count Voyage reports.
        class EmbeddingsDecoder < Crig::Wire::Decoder(
          Crig::Operation::Embedding,
          EmbeddingReply,
          Crig::HttpClient::WireFrame,
          EmbeddingsOut,
        )
          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(EmbeddingReply)
            Crig::Providers::Internal::Wire.classify_marker_keyed_frame(frame.as_str, ["data"]) do |json|
              EmbeddingReply.from_json(json)
            end
          end

          def decode(event : EmbeddingReply, writer : EmbeddingsOut) : Crig::Wire::Flow
            # The vectors only; `/embeddings` does not echo the texts back, so
            # the fold pairs them with what the request carried.
            vectors = event.data.map { |datum| Crig::Embeddings::Embedding.new("", datum.embedding) }
            writer.end(
              Crig::Embeddings::EmbeddingResponse.new(
                vectors,
                event.usage.to_usage,
                model: event.model,
              )
            )
          end
        end
      end
    end
  end
end
