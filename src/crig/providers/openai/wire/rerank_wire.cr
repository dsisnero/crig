require "json"
require "http/client"
require "uri"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/mode"
require "../../../encode_error"
require "../../../wire/capabilities"
require "../../../operation/rerank"
require "../../../operation/stamped"
require "../../../rerank"
require "../../internal/wire"
require "../config"

module Crig
  module Providers
    module OpenAI
      module Wire
        # One scored input (upstream `RerankResultEntry`, #2538). Servers split
        # on the score key (`relevance_score` or `score`) and on the document
        # echo (`document` or `text`), so both spellings decode to one shape.
        struct RerankResultEntry
          getter index : Int32
          getter relevance_score : Float64
          getter document : String?

          def initialize(@index : Int32, @relevance_score : Float64, @document : String? = nil)
          end

          def self.new(pull : JSON::PullParser) : self
            value = JSON::Any.new(pull)
            object = value.as_h? || raise JSON::ParseException.new("a rerank result is an object", 0, 0)
            index = (object["index"]?.try(&.as_i?) || raise JSON::ParseException.new("a rerank result names no index", 0, 0)).to_i32
            score = object["relevance_score"]? || object["score"]? ||
                    raise JSON::ParseException.new("a rerank result reports no score", 0, 0)
            score = score.as_f? || score.as_i?.try(&.to_f) ||
                    raise JSON::ParseException.new("a rerank score is a number", 0, 0)
            document = object["document"]?.try(&.as_s?) || object["text"]?.try(&.as_s?)
            new(index, score, document)
          end
        end

        # What a rerank reply reports besides its ranking: the tokens the query
        # and documents cost.
        struct RerankUsage
          include JSON::Serializable

          @[JSON::Field(default: 0)]
          @prompt_tokens : UInt64 = 0_u64
          getter prompt_tokens
          @[JSON::Field(default: 0)]
          @total_tokens : UInt64 = 0_u64
          getter total_tokens

          def initialize(@prompt_tokens : UInt64 = 0_u64, @total_tokens : UInt64 = 0_u64)
          end
        end

        # The rerank reply (upstream `RerankReply`): a ranking, the model the
        # server ranked with, and what it cost.
        struct RerankReply
          include JSON::Serializable

          getter model : String?
          getter results : Array(RerankResultEntry)
          getter usage : RerankUsage?

          def initialize(
            @results : Array(RerankResultEntry) = [] of RerankResultEntry,
            @model : String? = nil,
            @usage : RerankUsage? = nil,
          )
          end
        end

        # Decodes a whole rerank reply, keeping the provider's order (upstream
        # `RerankDecoder`).
        class RerankDecoder < Crig::Wire::Decoder(
          Crig::Operation::Rerank,
          RerankReply,
          Crig::HttpClient::WireFrame,
          Crig::Wire::Out(
            Crig::Operation::Rerank,
            Crig::Wire::Infallible,
            Crig::RerankResponse,
            Crig::Operation::Rerank::Fold,
          ),
        )
          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(RerankReply)
            Crig::Providers::Internal::Wire.classify_untyped_line(frame.as_str.to_slice) do |json|
              RerankReply.from_json(json)
            end
          end

          def decode(
            event : RerankReply,
            writer : Crig::Wire::Out(
              Crig::Operation::Rerank,
              Crig::Wire::Infallible,
              Crig::RerankResponse,
              Crig::Operation::Rerank::Fold,
            ),
          ) : Crig::Wire::Flow
            usage = event.usage
            normalized = if usage
                           Crig::Completion::Usage.new(
                             input_tokens: usage.prompt_tokens,
                             total_tokens: usage.total_tokens,
                           )
                         else
                           Crig::Completion::Usage.new
                         end
            results = event.results.map do |result|
              Crig::RerankResult.new(result.index, result.relevance_score, result.document)
            end
            writer.end(Crig::RerankResponse.new(results, event.model, normalized))
          end
        end

        # The reranking wire (upstream `providers::openai::wire::Rerank`,
        # #2538): a JSON `POST` of the query and the documents to the dialect's
        # rerank path, with the model in the body where the dialect sends one.
        # A dialect whose path is empty offers no reranking, and the request is
        # refused before it is built.
        class Rerank
          include Crig::Wire::Wire

          alias Op = Crig::Operation::Rerank
          alias Frame = Crig::HttpClient::WireFrame

          include Crig::Wire::Document::Reassembling(Frame)

          # The document this wire's frames rebuild (upstream
          # `Wire::Reassembler`): none, unless the wire's operation has one to
          # rebuild (every completion wire names its own).
          def reassembler : Crig::Wire::Document::Reassemble(Frame)
            Crig::Wire::Document::Unreassembled(Frame).new
          end

          alias Payload = Crig::Wire::Encoded

          # Which provider, and how to reach it.
          getter provider : OpenAIConfig
          # The reranker model.
          getter model : String
          # Return only the `top_n` highest-scoring documents, when set.
          getter top_n : Int32?

          def initialize(@provider : OpenAIConfig, @model : String, @top_n : Int32? = nil)
          end

          # Ask the server for only the `top_n` highest-scoring documents.
          def with_top_n(top_n : Int32) : self
            Rerank.new(@provider, @model, top_n)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(@provider.dialect.name)
              .model(@model)
              .capabilities(Crig::Wire::Capabilities.rerank(@provider.dialect.quirks.rerank_max_documents))
          end

          def encode(request : Op::Request, _mode : Crig::Wire::Mode) : Payload
            path = @provider.dialect.quirks.rerank_path
            if path.empty?
              raise Crig::EncodeError.request("#{@provider.dialect.name} offers no reranking endpoint")
            end

            body = JSON.build do |json|
              json.object do
                json.field "query", request.query
                json.field "documents" do
                  json.array { request.documents.each { |document| json.string(document) } }
                end
                json.field "model", @model if @provider.dialect.quirks.rerank_sends_model_field?
                if top_n = @top_n
                  json.field "top_n", top_n
                end
              end
            end

            target = URI.parse(@provider.uri(path, @provider.dialect.quirks.rerank_sends_model_field? ? nil : @model)).request_target
            # Crystal's request carries the request target; the host lives with
            # the transport that opens the connection.
            http_request = HTTP::Request.new("POST", target)
            http_request.headers["Content-Type"] = "application/json"
            @provider.authenticate.each { |name, value| http_request.headers[name] = value }
            @provider.apply_modality_envelope(http_request)
            Crig::Wire::Encoded.new(
              http_request,
              Crig::HttpClient::Framing::Whole,
              request_id_header: @provider.dialect.request_id_header,
              route: path,
              body: Crig::Wire::Body.new(body.to_slice),
            )
          end

          def decoder : RerankDecoder
            RerankDecoder.new
          end
        end
      end
    end
  end
end
