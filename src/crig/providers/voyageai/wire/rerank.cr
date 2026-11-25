require "json"
require "http/client"
require "uri"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/mode"
require "../../../wire/capabilities"
require "../../../operation/rerank"
require "../config"
require "./rerank_decoder"

module Crig
  module Providers
    module VoyageAI
      module Wire
        # The reranking wire (upstream `providers::voyageai::wire::Rerank`,
        # #2538): a JSON `POST` of the query and the documents to `/rerank`,
        # carrying the model and whatever options the caller set. An unset
        # option is absent, because Voyage's server default is "field absent".
        class Rerank
          include Crig::Wire::Wire
          include JSON::Serializable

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

          # The most documents `POST /rerank` orders in one call.
          MAX_RERANK_DOCUMENTS = 1000

          # The provider this wire speaks to.
          getter provider : VoyageAiConfig
          # The model to address.
          getter model : String
          # Return only the `top_k` most relevant documents. Nil returns them
          # all.
          getter top_k : Int32?
          # Whether the reply echoes each document's text back.
          getter? return_documents : Bool
          # Whether to truncate documents longer than the model's context.
          # Voyage's server default is `true`.
          getter truncation : Bool?

          def initialize(
            @provider : VoyageAiConfig,
            @model : String,
            @top_k : Int32? = nil,
            @return_documents : Bool = false,
            @truncation : Bool? = nil,
          )
          end

          # Order only the `top_k` most relevant documents.
          def with_top_k(top_k : Int32) : self
            Rerank.new(@provider, @model, top_k, @return_documents, @truncation)
          end

          # Ask Voyage to echo each ordered document's text back.
          def with_return_documents(return_documents : Bool) : self
            Rerank.new(@provider, @model, @top_k, return_documents, @truncation)
          end

          # Set whether overlong documents are truncated (`true`) or rejected
          # (`false`).
          def with_truncation(truncation : Bool) : self
            Rerank.new(@provider, @model, @top_k, @return_documents, truncation)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new("voyageai")
              .model(@model)
              .capabilities(Crig::Wire::Capabilities.rerank(MAX_RERANK_DOCUMENTS))
          end

          def encode(request : Op::Request, _mode : Crig::Wire::Mode) : Payload
            body = JSON.build do |json|
              json.object do
                json.field "query", request.query
                json.field "documents" do
                  json.array { request.documents.each { |document| json.string(document) } }
                end
                json.field "model", @model
                if top_k = @top_k
                  json.field "top_k", top_k
                end
                json.field "return_documents", @return_documents
                # `false` is a value the caller set, so only nil is absent.
                truncation = @truncation
                json.field "truncation", truncation unless truncation.nil?
              end
            end

            Crig::Wire::Encoded.new(
              @provider.post_request("/rerank"),
              Crig::HttpClient::Framing::Whole,
              route: "/rerank",
              body: Crig::Wire::Body.new(body.to_slice),
            )
          end

          def decoder : Crig::Providers::VoyageAI::Wire::RerankDecoder
            RerankDecoder.new
          end
        end
      end
    end
  end
end
