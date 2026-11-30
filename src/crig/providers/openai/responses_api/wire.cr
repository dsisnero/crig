require "http/client"
require "json"
require "uri"
require "../responses_api"
require "./request_builder"
require "./responses_replay_target"
require "./responses_media"
require "./responses_body"
require "./projection"
require "./decoder"
require "./document"
require "../wire"
require "../../internal/log_target"
require "../../../http_client"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/capabilities"
require "../../../wire/mode"
require "../../../completion/provider_capabilities"

module Crig
  module Providers
    module OpenAI
      # The Responses wire (upstream `providers::openai::responses_api::wire::
      # Responses`, #2538): request encoding for a dialect whose completion
      # route is `/responses`. It touches no socket, so a host can store one in
      # config and hand it to a driver.
      #
      # Adopted dialects encode prepared native history through the shared replay
      # contract. Remaining dialects use the registered typed builder until
      # their adoption slices. The contract decides the parameter subset, framing
      # and the reply's content-type tolerance; the mode decides whether the
      # request asks for a stream.
      struct Responses
        include Crig::Wire::Wire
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

        include Crig::Wire::Document::Reassembling(Frame)

        # The document this wire's frames rebuild (upstream
        # `Wire::Reassembler`): the `Response` object a unary reply's body is,
        # reassembled from the stream that stated it (`plans/v44.md` Phase 5).
        def reassembler : Crig::Wire::Document::Reassemble(Frame)
          ResponsesDocument.new
        end

        alias Payload = Crig::Wire::Encoded

        # Which provider, and how to reach it. The contract, the endpoint path,
        # the headers and the instruction placement all come from the dialect,
        # so a stored configuration rebuilds the same wire (upstream's shape).
        getter provider : OpenAIConfig
        # The model this wire addresses.
        getter model : String
        # Tools added to every request from this wire.
        getter tools : Array(ResponsesToolDefinition)
        # Whether Rig-generated tools request OpenAI's strict validation.
        getter? strict_tools : Bool
        # Where Rig's system instructions go.
        getter system_instructions : SystemInstructionsPlacement
        # The envelope this wire applies when a wrapping host owns it. Nil
        # applies the configuration's own envelope (authentication, identity
        # and the dialect's `completion_envelope` hook). A wrapper replaces the
        # dialect's envelope rather than adding to it, as upstream's
        # `encode_with_headers` closure states.
        getter envelope : Proc(OpenAIConfig, Crig::Completion::Request::CompletionRequest, HTTP::Headers, Nil)?

        def initialize(
          @provider : OpenAIConfig,
          @model : String,
          @tools : Array(ResponsesToolDefinition) = [] of ResponsesToolDefinition,
          @strict_tools : Bool = false,
          @system_instructions : SystemInstructionsPlacement = SystemInstructionsPlacement::Instructions,
          @envelope : Proc(OpenAIConfig, Crig::Completion::Request::CompletionRequest, HTTP::Headers, Nil)? = nil,
        )
        end

        # The provider descriptor name (`"openai"`), as records and telemetry
        # name it.
        def provider_name : String
          @provider.dialect.name
        end

        # Where the dialect's API lives, without the endpoint path.
        def base_url : String
          @provider.base_url
        end

        # Which Responses contract the endpoint speaks.
        def contract : Crig::Providers::OpenAI::Wire::ResponsesContract
          @provider.dialect.quirks.responses.contract
        end

        # The gateway's own instructions, merged ahead of the caller's preamble.
        # `nil` when the endpoint expects none.
        def instructions : String?
          @provider.instructions
        end

        # The reply header carrying the provider's transport request id.
        def request_id_header : String?
          @provider.dialect.request_id_header
        end

        # The endpoint path appended to the base URL. xAI's endpoint lives under
        # `/v1/responses`; every other dialect answers on `/responses`.
        def path : String
          @provider.dialect.quirks.responses.path
        end

        # Whether the endpoint relays another vendor's reasoning state, so the
        # reply's reasoning is issued by the upstream model rather than this
        # gateway.
        def upstream_reasoning_issuer? : Bool
          @provider.dialect.quirks.chat.upstream_reasoning_issuer?
        end

        # What a runtime accounts for about this endpoint. The xAI contract
        # does not compose native structured output with tools.
        def describe : Crig::Wire::Descriptor
          descriptor = Crig::Wire::Descriptor.new(provider_name)
            .model(@model)
            .capabilities(
              Crig::Wire::Capabilities.completion(
                Crig::Completion::ProviderCapabilities.new
                  .with_native_output_tool_composition(!contract.xai?)
              )
            )
            # The typed-options route this wire reads beside the shared section
            # (upstream `ReplayTarget::api`). The extension's Responses section is
            # keyed by the same name; the two are asserted together in
            # `spec/crig/providers/openai/extension_spec.cr`.
            .api("openai.responses")
          target = replay_target
          target ? descriptor.replay(target) : descriptor
        end

        # Adopted dialects share native input; the remaining typed branches
        # retire with their own policy slices (plans/v44.md Phase 6).
        def replay_target : ResponsesReplayTarget?
          ResponsesReplayTarget.new(self) if {Wire::Dialects::OPENAI.name, Wire::Dialects::XAI.name, Wire::Dialects::OPENROUTER.name, Wire::Dialects::COPILOT.name, Wire::Dialects::AZURE.name, Wire::Dialects::CHATGPT.name}.includes?(provider_name)
        end

        # The request to send for `request` in `mode`.
        #
        # A codex endpoint answers every request with an event stream, so it is
        # asked for one whatever the caller wanted: the reply is framed the
        # same way either way, and the driver folds it.
        def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
          codex = contract.codex?
          streaming = mode.streaming? || codex

          http_request = HTTP::Request.new("POST", URI.parse(uri).request_target)
          apply_envelope(request, http_request.headers)
          http_request.headers["Content-Type"] = "application/json"

          body = responses_request(request, streaming)
          Crig::Providers::Internal.trace_json(
            Crig::Providers::Internal::LogTarget::Completions,
            "Responses completion request",
            body,
          )

          encoded = Crig::Wire::Encoded.new(
            http_request,
            streaming ? Crig::HttpClient::Framing::Sse : Crig::HttpClient::Framing::Whole,
            request_id_header: request_id_header,
            route: path,
            body: Crig::Wire::Body.new(body.to_json.to_slice),
            projection: ResponsesProjection::PROJECT,
          )
          codex ? encoded.with_relaxed_content_type : encoded
        end

        # Stamp the request's envelope before the body is built: a wrapping
        # host's envelope replaces the dialect's, and either runs after the
        # shared authentication step.
        private def apply_envelope(request : Op::Request, headers : HTTP::Headers) : Nil
          if envelope = @envelope
            envelope.call(@provider, request, headers)
          else
            @provider.completion_headers(request, headers)
          end
        end

        # The decoder for one reply from this contract. The codex gateway's
        # replayed frames may omit their envelope bookkeeping, which no other
        # endpoint does; a gateway that relays another vendor's reasoning
        # scopes its replay to that upstream.
        def decoder : Crig::Wire::Decoder(Op, ResponsesEvent, Frame, ResponsesWriter)
          ResponsesDecoder.new(
            provider_name,
            repair_envelopes: contract.codex?,
            upstream_reasoning_issuer: upstream_reasoning_issuer?,
          )
        end

        # The Responses request this wire sends, before serialization: the
        # shared conversion, this wire's own tools, the gateway's instructions
        # and the contract's parameter subset.
        def responses_request(
          request : Op::Request,
          streaming : Bool,
        ) : JSON::Any
          if target = replay_target
            ResponsesBody.new(self, target).build(request, streaming)
          else
            typed_responses_request(request, streaming).to_json_value
          end
        end

        # Remaining dialects' typed builder; retirement is registered in P6/P8.
        private def typed_responses_request(request : Op::Request, streaming : Bool) : Crig::Providers::OpenAI::CompletionRequest
          typed = ResponsesRequestBuilder.new(
            @model,
            @system_instructions,
            @strict_tools,
          ).build(request)

          unless @tools.empty?
            tools = @strict_tools ? @tools.map(&.with_strict) : @tools
            typed = typed.with_tools(tools)
          end

          if gateway = instructions
            typed = typed.with_instructions(merge_instructions(gateway, typed.instructions))
          end

          typed = apply_contract(typed) if contract.codex?
          streaming ? typed.with_stream(true) : typed
        end

        # Sanitize every function schema for strict mode and send
        # `strict: true`, including the tools this wire adds.
        def with_strict_tools : self
          copy(strict_tools: true)
        end

        # Add a tool to every request from this wire.
        def with_tool(tool : ResponsesToolDefinition) : self
          copy(tools: @tools + [tool])
        end

        # Add tools to every request from this wire.
        def with_tools(tools : Enumerable(ResponsesToolDefinition)) : self
          copy(tools: @tools + tools.to_a)
        end

        # Put Rig's system instructions somewhere other than the default
        # placement.
        def with_system_instructions_placement(placement : SystemInstructionsPlacement) : self
          copy(system_instructions: placement)
        end

        # Send Rig's system instructions as `system` messages in `input`, for a
        # backend that rejects or ignores top-level `instructions`.
        def with_system_instructions_as_messages : self
          with_system_instructions_placement(SystemInstructionsPlacement::InputSystemMessages)
        end

        # Stamp a host's own headers onto every request this wire builds, after
        # the configuration's (a gateway's editor envelope). The wrapper owns
        # the whole envelope, so the dialect's `completion_envelope` does not
        # also run.
        def with_headers(headers : Hash(String, String)) : self
          host = headers
          copy(
            envelope: ->(provider : OpenAIConfig, _request : Crig::Completion::Request::CompletionRequest, target : HTTP::Headers) do
              provider.headers.each { |name, value| target[name] = value }
              host.each { |name, value| target[name] = value }
            end,
          )
        end

        # Upstream's encode_with_headers envelope, evaluated after preparation.
        def with_headers(&envelope : OpenAIConfig, Crig::Completion::Request::CompletionRequest, HTTP::Headers -> Nil) : self
          copy(envelope: envelope)
        end

        # The codex gateway takes the turn and the tools; sampling, storage,
        # metadata and structured output are not its to accept, and `store:
        # false` is the one value it wants stated. Reasoning items replay across
        # turns only with their encrypted payload, and this gateway stores
        # nothing.
        private def apply_contract(typed : Crig::Providers::OpenAI::CompletionRequest) : Crig::Providers::OpenAI::CompletionRequest
          params = typed.additional_parameters
          typed
            .with_temperature(nil)
            .with_max_output_tokens(nil)
            .with_additional_parameters(
              AdditionalParameters.new(
                include: params.include,
                truncation: params.truncation,
                prompt_cache_key: params.prompt_cache_key,
                prompt_cache_retention: params.prompt_cache_retention,
                previous_response_id: params.previous_response_id,
                reasoning: params.reasoning,
                store: false,
              ).ensure_encrypted_reasoning_include
            )
        end

        # Merge a gateway's own instructions ahead of the caller's preamble,
        # without repeating them when the preamble already carries them.
        private def merge_instructions(instructions : String, existing : String?) : String
          case existing.try(&.strip)
          when nil, ""
            instructions
          when .includes?(instructions)
            existing.as(String)
          else
            "#{instructions}\n\n#{existing}"
          end
        end

        private def uri : String
          @provider.uri(path)
        end

        private def copy(
          provider : OpenAIConfig = @provider,
          model : String = @model,
          tools : Array(ResponsesToolDefinition) = @tools,
          strict_tools : Bool = @strict_tools,
          system_instructions : SystemInstructionsPlacement = @system_instructions,
          envelope : Proc(OpenAIConfig, Crig::Completion::Request::CompletionRequest, HTTP::Headers, Nil)? = @envelope,
        ) : self
          Responses.new(
            provider: provider,
            model: model,
            tools: tools,
            strict_tools: strict_tools,
            system_instructions: system_instructions,
            envelope: envelope,
          )
        end

        # The stored form (upstream's derive): the configuration, the model, the
        # wire's own tools, and its two settings. The calling client's identity
        # headers are not part of it — a session token is a credential and
        # upstream's struct has no such field.
        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field("provider") { @provider.to_json(json) }
            json.field("model", @model)
            json.field("tools") { json.array { @tools.each(&.to_json(json)) } }
            json.field("strict_tools", @strict_tools)
            json.field("system_instructions", OpenAIConfig.placement_name(@system_instructions))
          end
        end

        # The wire a stored document describes.
        def self.from_json(string : String) : self
          value = JSON.parse(string)
          new(
            OpenAIConfig.from_json_value(value["provider"]),
            value["model"].as_s,
            tools: value["tools"]?.try(&.as_a?).try do |tools|
              tools.map { |tool| ResponsesToolDefinition.from_json(tool.to_json) }
            end || [] of ResponsesToolDefinition,
            strict_tools: value["strict_tools"]?.try(&.as_bool?) || false,
            system_instructions: value["system_instructions"]?.try(&.as_s?).try do |name|
              OpenAIConfig.parse_placement(name)
            end || SystemInstructionsPlacement::Instructions,
          )
        end
      end
    end
  end
end
