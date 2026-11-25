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
            include Crig::Wire::Document::Reassembling
            include Crig::Completion::Options::Mapper

            # Every option is refused until this wire's provider phase maps it
            # (Guarantee 1: no wire drops an option silently).
            def map_options(
              request : Crig::Completion::Request::CompletionRequest,
              fields : Crig::Completion::Options::OptionFields,
            ) : Crig::Completion::Options::OptionMap
              refuse_unmapped_options(fields, describe.name)
            end

            alias Op = Crig::Operation::Completion
            alias Frame = Crig::HttpClient::WireFrame

            # The document this wire's frames rebuild (upstream
            # `Wire::Reassembler`): it records none until this family's rebuild
            # lands, so a streamed reply states `raw` as `null`
            # (`plans/v44.md` Phase 5).
            def reassembler : Crig::Wire::Document::Reassemble
              Crig::Wire::Document::Unreassembled.new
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
                .telemetry(
                  ->(mode : Crig::Wire::Mode) do
                    if mode.streaming?
                      Crig::Telemetry::GenAiOperation::InteractionsStreaming
                    else
                      Crig::Telemetry::GenAiOperation::Interactions
                    end
                  end
                )
            end

            def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
              request = request.replayable_to([Crig::Completion::Issuer.new(Gemini::ISSUER)])
              streaming = mode.streaming?
              body = Crig::Providers::Gemini::Interactions.create_request_body(@model, request, streaming)
              json = body.to_json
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

          # The wire that reads an existing interaction, or resumes its event
          # stream (upstream `interactions_api::InteractionResume`, #2538).
          #
          # Unary mode retrieves the resource once. Streaming mode resumes after
          # `last_event_id`, or from the beginning if no event id is supplied. The
          # request contributes nothing: what to read is this wire's own data.
          class InteractionResume
            include Crig::Wire::Wire
            include Crig::Wire::Document::Reassembling
            include Crig::Completion::Options::Mapper

            # Every option is refused until this wire's provider phase maps it
            # (Guarantee 1: no wire drops an option silently).
            def map_options(
              request : Crig::Completion::Request::CompletionRequest,
              fields : Crig::Completion::Options::OptionFields,
            ) : Crig::Completion::Options::OptionMap
              refuse_unmapped_options(fields, describe.name)
            end

            alias Op = Crig::Operation::Completion
            alias Frame = Crig::HttpClient::WireFrame

            # The document this wire's frames rebuild (upstream
            # `Wire::Reassembler`): it records none until this family's rebuild
            # lands, so a streamed reply states `raw` as `null`
            # (`plans/v44.md` Phase 5).
            def reassembler : Crig::Wire::Document::Reassemble
              Crig::Wire::Document::Unreassembled.new
            end

            alias Payload = Crig::Wire::Encoded

            # The key and the API root.
            getter provider : GeminiConfig
            # The interaction to read.
            getter interaction_id : String
            # The last event the consumer saw, so a resumed stream does not
            # redeliver it. `nil` resumes from the beginning, as the API defaults.
            getter last_event_id : String?

            def initialize(@provider : GeminiConfig, @interaction_id : String, @last_event_id : String? = nil)
            end

            # Resume a streamed read after the event `last_event_id`.
            def after_event(last_event_id : String) : self
              self.class.new(@provider, @interaction_id, last_event_id)
            end

            # The interaction names its own model, so this wire addresses none.
            def describe : Crig::Wire::Descriptor
              Crig::Wire::Descriptor.new(Gemini::PROVIDER_NAME)
                .telemetry(
                  ->(mode : Crig::Wire::Mode) do
                    if mode.streaming?
                      Crig::Telemetry::GenAiOperation::InteractionsStreaming
                    else
                      Crig::Telemetry::GenAiOperation::Interactions
                    end
                  end
                )
            end

            def encode(_request : Op::Request, mode : Crig::Wire::Mode) : Payload
              path, framing = if mode.streaming?
                                {"#{Crig::Providers::Gemini::Interactions.build_interaction_stream_path(@interaction_id, @last_event_id)}&alt=sse", Crig::HttpClient::Framing::Sse}
                              else
                                {"/v1beta/interactions/#{@interaction_id}", Crig::HttpClient::Framing::Whole}
                              end
              http_request = HTTP::Request.new("GET", URI.parse(@provider.interactions_uri(path)).request_target)
              http_request.headers[GeminiConfig::INTERACTIONS_KEY_HEADER] = @provider.api_key.expose

              Crig::Wire::Encoded.new(
                http_request,
                framing,
                route: "/v1beta/interactions/:id",
                body: Crig::Wire::Body.empty,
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
