require "http/client"
require "json"
require "uri"
require "../responses_api"
require "./request_builder"
require "./projection"
require "./decoder"
require "../wire"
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
      # The body is built through the ported Responses request types, so the
      # wire and the legacy provider model emit the same request for the same
      # turn. The contract decides the request's parameter subset, the framing
      # and the reply's content-type tolerance; the mode decides whether the
      # request asks for a stream.
      struct Responses
        include Crig::Wire::Wire

        alias Op = Crig::Operation::Completion
        alias Frame = Crig::HttpClient::WireFrame
        alias Payload = Crig::Wire::Encoded

        # The provider descriptor name (`"openai"`), as records and telemetry
        # name it.
        getter provider : String
        # The model this wire addresses.
        getter model : String
        # Where the dialect's API lives, without the endpoint path.
        getter base_url : String
        # Which Responses contract the endpoint speaks.
        getter contract : Crig::Providers::OpenAI::Wire::ResponsesContract
        # Tools added to every request from this wire.
        getter tools : Array(ResponsesToolDefinition)
        # Whether Rig-generated tools request OpenAI's strict validation.
        getter? strict_tools : Bool
        # Where Rig's system instructions go.
        getter system_instructions : SystemInstructionsPlacement
        # The gateway's own instructions, merged ahead of the caller's
        # preamble. `nil` when the endpoint expects none.
        getter instructions : String?
        # Headers the host adds to every request (authentication, identity).
        # The wire adds none of its own beyond the content type.
        getter headers : Hash(String, String)
        # The reply header carrying the provider's transport request id.
        getter request_id_header : String?
        # The endpoint path appended to the base URL. xAI's endpoint lives
        # under `/v1/responses`; every other dialect answers on `/responses`.
        getter path : String
        # Whether the endpoint relays another vendor's reasoning state, so the
        # reply's reasoning is issued by the upstream model rather than this
        # gateway.
        getter? upstream_reasoning_issuer : Bool

        def initialize(
          @provider : String,
          @model : String,
          @base_url : String = Crig::Providers::OpenAI::OPENAI_API_BASE_URL,
          @contract : Crig::Providers::OpenAI::Wire::ResponsesContract = Crig::Providers::OpenAI::Wire::ResponsesContract::Openai,
          @tools : Array(ResponsesToolDefinition) = [] of ResponsesToolDefinition,
          @strict_tools : Bool = false,
          @system_instructions : SystemInstructionsPlacement = SystemInstructionsPlacement::Instructions,
          @instructions : String? = nil,
          @headers : Hash(String, String) = {} of String => String,
          @request_id_header : String? = "x-request-id",
          @path : String = "/responses",
          @upstream_reasoning_issuer : Bool = false,
        )
        end

        # What a runtime accounts for about this endpoint. The xAI contract
        # does not compose native structured output with tools.
        def describe : Crig::Wire::Descriptor
          Crig::Wire::Descriptor.new(@provider)
            .model(@model)
            .capabilities(
              Crig::Wire::Capabilities.completion(
                Crig::Completion::ProviderCapabilities.new
                  .with_native_output_tool_composition(!@contract.xai?)
              )
            )
        end

        # The request to send for `request` in `mode`.
        #
        # A codex endpoint answers every request with an event stream, so it is
        # asked for one whatever the caller wanted: the reply is framed the
        # same way either way, and the driver folds it.
        def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
          codex = @contract.codex?
          streaming = mode.streaming? || codex
          typed = responses_request(request, streaming)

          http_request = HTTP::Request.new("POST", URI.parse(uri).request_target)
          http_request.headers["Content-Type"] = "application/json"
          @headers.each { |name, value| http_request.headers[name] = value }

          encoded = Crig::Wire::Encoded.new(
            http_request,
            streaming ? Crig::HttpClient::Framing::Sse : Crig::HttpClient::Framing::Whole,
            request_id_header: @request_id_header,
            route: @path,
            body: Crig::Wire::Body.new(typed.to_json_value.to_json.to_slice),
            projection: ResponsesProjection::PROJECT,
          )
          codex ? encoded.with_relaxed_content_type : encoded
        end

        # The decoder for one reply from this contract. The codex gateway's
        # replayed frames may omit their envelope bookkeeping, which no other
        # endpoint does; a gateway that relays another vendor's reasoning
        # scopes its replay to that upstream.
        def decoder : Crig::Wire::Decoder(Op, ResponsesEvent, Frame, ResponsesWriter)
          ResponsesDecoder.new(
            @provider,
            repair_envelopes: @contract.codex?,
            upstream_reasoning_issuer: @upstream_reasoning_issuer,
          )
        end

        # The Responses request this wire sends, before serialization: the
        # shared conversion, this wire's own tools, the gateway's instructions
        # and the contract's parameter subset.
        def responses_request(
          request : Op::Request,
          streaming : Bool,
        ) : Crig::Providers::OpenAI::CompletionRequest
          typed = ResponsesRequestBuilder.new(
            @model,
            @system_instructions,
            @strict_tools,
          ).build(request)

          unless @tools.empty?
            tools = @strict_tools ? @tools.map(&.with_strict) : @tools
            typed = typed.with_tools(tools)
          end

          if gateway = @instructions
            typed = typed.with_instructions(merge_instructions(gateway, typed.instructions))
          end

          typed = apply_contract(typed) if @contract.codex?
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

        # Record the reply's reasoning as issued by the upstream model, for a
        # gateway that relays another vendor's reasoning state.
        def with_upstream_reasoning_issuer : self
          copy(upstream_reasoning_issuer: true)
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
          "#{@base_url.rstrip('/')}/#{@path.lstrip('/')}"
        end

        private def copy(
          provider : String = @provider,
          model : String = @model,
          base_url : String = @base_url,
          contract : Crig::Providers::OpenAI::Wire::ResponsesContract = @contract,
          tools : Array(ResponsesToolDefinition) = @tools,
          strict_tools : Bool = @strict_tools,
          system_instructions : SystemInstructionsPlacement = @system_instructions,
          instructions : String? = @instructions,
          headers : Hash(String, String) = @headers,
          request_id_header : String? = @request_id_header,
          path : String = @path,
          upstream_reasoning_issuer : Bool = @upstream_reasoning_issuer,
        ) : self
          Responses.new(
            provider: provider,
            model: model,
            base_url: base_url,
            contract: contract,
            tools: tools,
            strict_tools: strict_tools,
            system_instructions: system_instructions,
            instructions: instructions,
            headers: headers,
            request_id_header: request_id_header,
            path: path,
            upstream_reasoning_issuer: upstream_reasoning_issuer,
          )
        end
      end
    end
  end
end
