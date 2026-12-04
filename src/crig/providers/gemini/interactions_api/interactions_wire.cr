require "http/client"
require "uri"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/mode"
require "../../../operation/completion"
require "../../internal/log_target"
require "../../../telemetry/gen_ai_operation"
require "../config"
require "../interactions_api"
require "./interactions_decoder"
require "./interactions_document"
require "./interactions_options"
require "./interactions_replay_target"
require "./interactions_body"

module Crig
  module Providers
    module Gemini
      module Interactions
        # The Interactions family's wires. They sit under `Wire` so the family's
        # own `Interactions` module is still the name that reaches
        # `create_request_body`: a class named `Interactions` beside it would
        # shadow it for every reference inside the family.
        module Wire
          # The wire that creates interactions (upstream `interactions_api::Interactions`,
          # #2538): `POST /v1beta/interactions`.
          #
          # Unary mode reads one whole resource; streaming mode asks for SSE and
          # states `stream: true` in the body as well as the path, because the
          # mode is part of this request's bytes. The credential rides the
          # `x-goog-api-key` header, not the query the rest of the provider uses.
          class Interactions
            include Crig::Wire::Wire
            include Crig::Completion::Options::Mapper

            # Endpoint-specific mapping; a resumed read refuses every set option.
            def map_options(
              request : Crig::Completion::Request::CompletionRequest,
              fields : Crig::Completion::Options::OptionFields,
            ) : Crig::Completion::Options::OptionMap
              InteractionsOptions.map(request.model || @model, fields)
            end

            alias Op = Crig::Operation::Completion
            alias Frame = Crig::HttpClient::WireFrame

            include Crig::Wire::Document::Reassembling(Frame)

            # The interaction resource this wire's frames rebuild (upstream
            # `Wire::Reassembler`), so a streamed reply's `raw` is the resource
            # a unary reply states.
            def reassembler : Crig::Wire::Document::Reassemble(Frame)
              InteractionsDocument.new
            end

            alias Payload = Crig::Wire::Encoded

            # The key and the API root.
            getter provider : GeminiConfig
            # The model to address, e.g. `GEMINI_2_5_FLASH`.
            getter model : String

            def initialize(@provider : GeminiConfig, @model : String)
            end

            # The interactions provider name and model, the API a typed provider
            # option's Interactions section is keyed by, and the span names this
            # endpoint records per mode: `interactions` unary,
            # `interactions_streaming` streamed.
            def describe : Crig::Wire::Descriptor
              Crig::Wire::Descriptor.new(Gemini::PROVIDER_NAME)
                .model(@model)
                .api("gemini.interactions")
                .replay(replay_target)
                .telemetry(
                  ->(_mode : Crig::Wire::Mode) { Crig::Telemetry::GenAiOperation::Chat }
                )
            end

            def replay_target : InteractionsReplayTarget
              InteractionsReplayTarget.new(self)
            end

            def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
              streaming = mode.streaming?
              json = InteractionsBody.new(self).build(request, streaming)
              Crig::Providers::Internal.trace_json(
                streaming ? Crig::Providers::Internal::LogTarget::Streaming : Crig::Providers::Internal::LogTarget::Completions,
                "Gemini interactions completion request",
                json,
              )

              path, framing = if streaming
                                {"/v1beta/interactions?alt=sse", Crig::HttpClient::Framing::Sse}
                              else
                                {"/v1beta/interactions", Crig::HttpClient::Framing::Whole}
                              end
              http_request = HTTP::Request.new("POST", URI.parse(@provider.interactions_uri(path)).request_target)
              http_request.headers["Content-Type"] = "application/json"
              http_request.headers[GeminiConfig::INTERACTIONS_KEY_HEADER] = @provider.api_key.expose

              # Gemini supplies no transport request-id response header.
              Crig::Wire::Encoded.new(
                http_request,
                framing,
                route: "/v1beta/interactions",
                body: Crig::Wire::Body.new(json.to_slice),
              )
            end

            def decoder : InteractionsDecoder
              InteractionsDecoder.new
            end
          end
        end
      end
    end
  end
end
