require "http/client"
require "uri"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/mode"
require "../../../wire/decoder"
require "../../../operation/completion"
require "../../internal/log_target"
require "../../../telemetry/gen_ai_operation"
require "../config"
require "../types"
require "../thought_replay"
require "./generate_content_decoder"
require "./generate_content_document"
require "./generate_content_replay_target"
require "./generate_content_body"
require "./generate_content_options"

module Crig
  module Providers
    module Gemini
      module Wire
        # The GenerateContent completion wire (upstream
        # `providers::gemini::completion::GenerateContent`, #2538): unary
        # `generateContent` and SSE `streamGenerateContent`, both speaking the
        # `?key=` query this family authenticates with and both folded by
        # `GenerateContentDecoder`.
        #
        # Prepared history goes through the native target and parts encoder.
        # The endpoint, cache handle and thought replay policy belong to this wire.
        class GenerateContent
          include Crig::Wire::Wire
          include Crig::Completion::Options::Mapper

          # Route-aware catalog reasoning, sampling and explicit refusals.
          def map_options(
            request : Crig::Completion::Request::CompletionRequest,
            fields : Crig::Completion::Options::OptionFields,
          ) : Crig::Completion::Options::OptionMap
            GenerateContentOptions.map(request.model || @model, GenerationRoute::Rest, fields)
          end

          alias Op = Crig::Operation::Completion
          alias Frame = Crig::HttpClient::WireFrame

          include Crig::Wire::Document::Reassembling(Frame)

          # The `generateContent` body this wire's frames rebuild (upstream
          # `Wire::Reassembler`), so a streamed reply's `raw` is the body a unary
          # reply's bytes are.
          def reassembler : Crig::Wire::Document::Reassemble(Frame)
            GenerateContentDocument.new
          end

          alias Payload = Crig::Wire::Encoded

          # The key and the API root.
          getter provider : GeminiConfig
          # The model to address, e.g. `GEMINI_2_5_FLASH`.
          getter model : String
          # The `cachedContents/<id>` handle every request reads its prefix
          # from, when one is set.
          getter cached_content : String?
          # Which thought signatures requests re-send.
          getter thought_replay : ThoughtReplay

          def initialize(
            @provider : GeminiConfig,
            @model : String,
            @cached_content : String? = nil,
            @thought_replay : ThoughtReplay = ThoughtReplay::All,
          )
          end

          # The GenerateContent provider name and model, the API a typed provider
          # option's GenerateContent section is keyed by, and its operation in
          # both modes, as the pinned Wire implementation states it.
          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(Gemini::PROVIDER_NAME)
              .model(@model)
              .api("gemini.generate_content")
              .replay(replay_target)
              .telemetry(
                ->(_mode : Crig::Wire::Mode) do
                  Crig::Telemetry::GenAiOperation::GenerateContent
                end
              )
          end

          def replay_target : GenerateContentReplayTarget
            GenerateContentReplayTarget.new(self)
          end

          def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
            # The request may name a model of its own; the wire's is the default.
            model = Gemini.resolve_request_model(@model, request)
            json = GenerateContentBody.new(self).build(request)

            path, framing, target = if mode.streaming?
                                      {Gemini.streaming_endpoint(model), Crig::HttpClient::Framing::Sse, Crig::Providers::Internal::LogTarget::Streaming}
                                    else
                                      {Gemini.completion_endpoint(model), Crig::HttpClient::Framing::Whole, Crig::Providers::Internal::LogTarget::Completions}
                                    end
            Crig::Providers::Internal.trace_json(target, "Gemini completion request", json)

            # A streamed request asks for SSE in its query; the credential rides
            # the same query, after it.
            path = "#{path}?alt=sse" if mode.streaming?
            http_request = HTTP::Request.new("POST", URI.parse(@provider.uri(path)).request_target)
            http_request.headers["Content-Type"] = "application/json"

            Crig::Wire::Encoded.new(
              http_request,
              framing,
              route: path,
              body: Crig::Wire::Body.new(json.to_slice),
              projection: GenerateContentProjection::PROJECT,
              analysis_only: ->(frame : Crig::HttpClient::WireFrame) { GenerateContentFrame.analysis_only?(frame.as_str) },
            )
          end

          # The decoder for one reply from this wire.
          def decoder : GenerateContentDecoder
            GenerateContentDecoder.new
          end

          # The same wire re-sending thought signatures as `replay` says
          # (upstream `GenerateContent::thought_replay`).
          def with_thought_replay(replay : ThoughtReplay) : self
            self.class.new(@provider, @model, @cached_content, replay)
          end

          # The same wire reading its prefix from an explicit
          # `cachedContents/<id>` handle (upstream
          # `GenerateContent::with_cached_content`). Encoding rejects a request
          # that also sets its own system instruction, tools or tool choice.
          def with_cached_content(name : String) : self
            self.class.new(@provider, @model, name, @thought_replay)
          end
        end
      end
    end
  end
end
