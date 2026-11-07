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
require "../../../wire/reply"
require "../../../operation/embedding"
require "../config"

module Crig
  module Providers
    module Cohere
      module Wire
        # The most texts Cohere embeds in one `/v1/embed` call.
        EMBED_MAX_DOCUMENTS = 96
        # The retrieval role stored document chunks are embedded with.
        DEFAULT_EMBED_INPUT_TYPE = "search_document"

        # The markers that recognize a `/v1/embed` reply, including the error
        # envelope Cohere can answer a **200** with (upstream `EMBED_REPLY_MARKERS`).
        EMBED_REPLY_MARKERS = ["embeddings", "message"]

        # One `/v1/embed` reply (upstream `CohereEmbeddingResponse`): the
        # vectors, the id the response reports, and the billed units. Fields
        # this build does not model (the echoed texts, `meta.api_version`,
        # warnings) are ignored but stay in the reply's `raw`.
        struct EmbeddingReply
          include JSON::Serializable

          getter id : String
          getter embeddings : Array(Array(Float64))
          getter meta : EmbeddingMeta?

          def initialize(@id : String, @embeddings : Array(Array(Float64)), @meta : EmbeddingMeta? = nil)
          end
        end

        # A `/v1/embed` reply's metadata.
        struct EmbeddingMeta
          include JSON::Serializable

          getter billed_units : EmbeddingBilledUnits?

          def initialize(@billed_units : EmbeddingBilledUnits? = nil)
          end
        end

        # The units a `/v1/embed` reply bills (upstream `BilledUnits`).
        struct EmbeddingBilledUnits
          include JSON::Serializable

          @[JSON::Field(key: "input_tokens")]
          getter input_tokens : Int32?
          @[JSON::Field(key: "output_tokens")]
          getter output_tokens : Int32?
          getter search_units : Int32?
          getter classifications : Int32?
          getter images : Int32?

          def initialize(
            @input_tokens : Int32? = nil,
            @output_tokens : Int32? = nil,
            @search_units : Int32? = nil,
            @classifications : Int32? = nil,
            @images : Int32? = nil,
          )
          end

          # The token counters, straight through; `total_tokens` is the sum of
          # whichever counters Cohere sent — an embed bills input only, so it
          # reports `input_tokens` and `total_tokens`, no `output_tokens`.
          def to_usage : Crig::Completion::Usage
            input = @input_tokens.try(&.to_i64)
            output = @output_tokens.try(&.to_i64)
            total = if input.nil? && output.nil?
                      nil
                    else
                      (input || 0_i64) + (output || 0_i64)
                    end
            Crig::Completion::Usage.new(
              input_tokens: input,
              output_tokens: output,
              total_tokens: total,
            )
          end
        end

        # The text-embedding wire (upstream `providers/cohere/wire.rs::Embeddings`,
        # #2538, #2548): `POST /v1/embed` with a batch of texts.
        #
        # The reply's vectors are the operation's end; their documents are not
        # on the wire, so the fold pairs them with the texts the request
        # carried. The width is metadata, never a request parameter.
        class Embeddings
          include Crig::Wire::Wire

          alias Op = Crig::Operation::Embedding
          alias Frame = Crig::HttpClient::WireFrame
          alias Payload = Crig::Wire::Encoded

          # The provider this wire speaks to.
          getter provider : CohereConfig
          # The model to address.
          getter model : String
          # The width this wire reports, from the caller or the model's
          # published dimensions. Zero means neither named one.
          getter ndims : Int32
          # Cohere's retrieval prompt: `search_document` for stored chunks,
          # `search_query` for queries, `classification`, `clustering`.
          getter input_type : String

          def initialize(@provider : CohereConfig, @model : String, @ndims : Int32, @input_type : String = DEFAULT_EMBED_INPUT_TYPE)
          end

          # Embed for a different purpose than storing chunks.
          def with_input_type(input_type : String) : self
            self.class.new(@provider, @model, @ndims, input_type)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(Cohere::ISSUER)
              .model(@model)
              .capabilities(Crig::Wire::Capabilities.embedding(EMBED_MAX_DOCUMENTS, @ndims))
          end

          def encode(request : Op::Request, _mode : Crig::Wire::Mode) : Payload
            body = JSON.build do |json|
              json.object do
                json.field "model", @model
                json.field "texts" do
                  json.array { request.each { |text| json.string(text) } }
                end
                json.field "input_type", @input_type
              end
            end

            target = URI.parse("#{@provider.base_url}/v1/embed").request_target
            http_request = HTTP::Request.new("POST", target)
            http_request.headers["Content-Type"] = "application/json"
            http_request.headers["Authorization"] = "Bearer #{@provider.api_key.expose}"
            Crig::Wire::Encoded.new(
              http_request,
              Crig::HttpClient::Framing::Whole,
              route: "/v1/embed",
              body: Crig::Wire::Body.new(body.to_slice),
            )
          end

          def decoder : EmbeddingsDecoder
            EmbeddingsDecoder.new(@model)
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

        # Decodes one `/v1/embed` reply for texts (upstream
        # `wire::EmbeddingsDecoder`).
        class EmbeddingsDecoder < Crig::Wire::Decoder(
          Crig::Operation::Embedding,
          JSON::Any,
          Crig::HttpClient::WireFrame,
          EmbeddingsOut,
        )
          # The model the request addressed, which Cohere's reply does not name.
          @model : String

          def initialize(@model : String)
          end

          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(JSON::Any)
            Crig::Providers::Internal::Wire.classify_marker_keyed_frame(
              frame.as_str,
              EMBED_REPLY_MARKERS,
            ) { |json| JSON.parse(json) }
          end

          def decode(event : JSON::Any, writer : EmbeddingsOut) : Crig::Wire::Flow
            # Cohere answers a failed embed with a **200** and an error
            # envelope; the body is preserved so the driver attaches the status
            # it arrived under.
            unless event["embeddings"]?
              raise Crig::ProviderError.from_provider_body(event.to_json)
            end

            reply = EmbeddingReply.from_json(event.to_json)
            usage = reply.meta.try(&.billed_units).try(&.to_usage) || Crig::Completion::Usage.new
            vectors = reply.embeddings.map do |vector|
              Crig::Embeddings::Embedding.new("", vector)
            end

            writer.end(
              Crig::Embeddings::EmbeddingResponse.new(
                vectors,
                usage,
                model: @model,
                response_id: reply.id,
              )
            )
          end
        end
      end
    end
  end
end
