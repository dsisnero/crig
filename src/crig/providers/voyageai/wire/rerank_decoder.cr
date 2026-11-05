require "json"
require "../../../wire"
require "../../../wire/decoder"
require "../../../wire/flow"
require "../../../wire/out"
require "../../../operation/rerank"
require "../../../operation/stamped"
require "../../../rerank"
require "../../internal/wire"
require "../rerank_api_response"
require "./rerank_reply"

module Crig
  module Providers
    module VoyageAI
      module Wire
        # Decodes one `/rerank` reply (upstream `RerankDecoder`, #2538): the
        # ranking, or the error envelope Voyage answers a 200 with.
        #
        # A ranking is recognized by its `data` (or `message`) marker, an error
        # envelope by `message` alone, and the ranking diagnostic is kept when
        # neither shape decodes.
        class RerankDecoder < Crig::Wire::Decoder(
          Crig::Operation::Rerank,
          RerankReply,
          Crig::HttpClient::WireFrame,
          Crig::Wire::Out(
            Crig::Operation::Rerank,
            Crig::Wire::Infallible,
            Crig::RerankResponse,
            Crig::Operation::Stamped(Crig::Operation::Rerank),
          ),
        )
          RERANK_REPLY_MARKERS = ["data", "message"]
          RERANK_ERROR_MARKERS = ["message"]

          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(RerankReply)
            Crig::Providers::Internal::Wire.classify_or(
              frame.as_str,
              ->(data : String) {
                Crig::Providers::Internal::Wire.classify_marker_keyed_frame(
                  data,
                  RERANK_REPLY_MARKERS,
                ) do |json|
                  RerankReply.ranking(VoyageAI::RerankApiResponse.from_json(json))
                end
              },
              ->(data : String) {
                Crig::Providers::Internal::Wire.classify_marker_keyed_frame(
                  data,
                  RERANK_ERROR_MARKERS,
                ) do |_json|
                  RerankReply.failure(data)
                end
              },
            )
          end

          def decode(
            event : RerankReply,
            writer : Crig::Wire::Out(
              Crig::Operation::Rerank,
              Crig::Wire::Infallible,
              Crig::RerankResponse,
              Crig::Operation::Stamped(Crig::Operation::Rerank),
            ),
          ) : Crig::Wire::Flow
            unless reply = event.ranking
              # Preserve the provider's body; the driver adds the HTTP status it
              # arrived under.
              raise Crig::ProviderError.from_provider_body(event.failure || "")
            end

            # Voyage reports one count; every token of a rerank is input.
            tokens = reply.usage.total_tokens.to_i64
            usage = Crig::Completion::Usage.new(input_tokens: tokens, total_tokens: tokens)
            results = reply.data.map do |data|
              Crig::RerankResult.new(data.index, data.relevance_score, data.document)
            end
            writer.end(Crig::RerankResponse.new(results, reply.model, usage))
          end
        end
      end
    end
  end
end
