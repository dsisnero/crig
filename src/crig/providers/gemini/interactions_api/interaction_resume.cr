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

module Crig::Providers::Gemini::Interactions::Wire
  # The wire that reads an existing interaction, or resumes its event
  # stream (upstream `interactions_api::InteractionResume`, #2538).
  #
  # Unary mode retrieves the resource once. Streaming mode resumes after
  # `last_event_id`, or from the beginning if no event id is supplied. The
  # request contributes nothing: what to read is this wire's own data.
  class InteractionResume
    include Crig::Wire::Wire
    include Crig::Completion::Options::Mapper

    # Endpoint-specific mapping; a resumed read refuses every set option.
    def map_options(
      request : Crig::Completion::Request::CompletionRequest,
      fields : Crig::Completion::Options::OptionFields,
    ) : Crig::Completion::Options::OptionMap
      reason = "a resumed interaction is read, not created; its options were fixed when it was created"
      Crig::Completion::Options::OptionMap.new(
        reasoning: Crig::Completion::Options::Mapping.of(fields.reasoning) { Crig::Completion::Options::Mapping.unsupported(reason) },
        cache: Crig::Completion::Options::Mapping.of(fields.cache) { Crig::Completion::Options::Mapping.unsupported(reason) },
        service_tier: Crig::Completion::Options::Mapping.of(fields.service_tier) { Crig::Completion::Options::Mapping.unsupported(reason) },
        verbosity: Crig::Completion::Options::Mapping.of(fields.verbosity) { Crig::Completion::Options::Mapping.unsupported(reason) },
        parallel_tool_calls: Crig::Completion::Options::Mapping.of(fields.parallel_tool_calls) { Crig::Completion::Options::Mapping.unsupported(reason) },
        top_p: Crig::Completion::Options::Mapping.of(fields.top_p) { Crig::Completion::Options::Mapping.unsupported(reason) },
        seed: Crig::Completion::Options::Mapping.of(fields.seed) { Crig::Completion::Options::Mapping.unsupported(reason) },
        stop: Crig::Completion::Options::Mapping.of_stop(fields.stop) { Crig::Completion::Options::Mapping.unsupported(reason) },
      )
    end

    alias Op = Crig::Operation::Completion
    alias Frame = Crig::HttpClient::WireFrame

    # The interaction resource this wire's frames rebuild (upstream
    # `Wire::Reassembler`), so a streamed reply's `raw` is the resource
    # a unary reply states.
    def reassembler : Crig::Wire::Document::Reassemble(Frame)
      InteractionsDocument.new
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
        .replay(replay_target)
        .telemetry(
          ->(_mode : Crig::Wire::Mode) { Crig::Telemetry::GenAiOperation::Chat }
        )
    end

    def replay_target : InteractionsReplayTarget
      InteractionsReplayTarget.new(self)
    end

    def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
      params = Crig::Completion::Options::FinalBody.request_params(replay_target, request) do |input|
        unless input.raw_tools.empty?
          raise Crig::EncodeError.request("a resumed interaction takes no `additional_params.tools` or provider tools: it is read, not created")
        end
        {} of String => JSON::Any
      end
      unless params.empty?
        raise Crig::EncodeError.request("a resumed interaction takes no provider options or `additional_params`: it is read, not created")
      end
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
