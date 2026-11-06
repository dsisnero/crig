require "http/client"
require "uri"
require "./dialects"
require "./messages_decoder"
require "../config"
require "../completion"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/capabilities"
require "../../../wire/mode"
require "../../../completion/provider_capabilities"

module Crig
  module Providers
    module Anthropic
      module Wire
        # The Messages wire (upstream `wire::Messages`, #2538, #2548):
        # `POST {base_url}/v1/messages` with the provider's own headers, one
        # body built through the ported request types, and a decoder that folds
        # the reply into the turn.
        #
        # The body defaults `max_tokens` from the dialect, exactly as upstream
        # does: Anthropic requires the field, so a wire that cannot supply one
        # refuses the request here rather than sending one the API rejects.
        #
        # Divergence (registered in `plans/v43.md`): a streamed request is
        # refused at encode time until the SSE half of `MessagesDecoder` is
        # ported, so no request leaves that the decoder cannot fold.
        class Messages
          include Crig::Wire::Wire

          alias Op = Crig::Operation::Completion
          alias Frame = Crig::HttpClient::WireFrame
          alias Payload = Crig::Wire::Encoded

          # The provider this wire speaks to.
          getter provider : AnthropicConfig
          # The model this wire addresses.
          getter model : String
          # What `max_tokens` defaults to when the caller sets none. `nil` means
          # a request without one is refused rather than sent.
          getter default_max_tokens : Int32?
          # Manual prompt caching, when asked for.
          getter? prompt_caching : Bool
          # Anthropic's automatic prompt caching, when asked for.
          getter? automatic_caching : Bool
          # TTL for the automatic breakpoint. `nil` takes the API default.
          getter automatic_caching_ttl : CacheTtl?
          # Whether rig-generated tools ask for the provider's strict
          # validation.
          getter? strict_tools : Bool

          def initialize(
            @provider : AnthropicConfig,
            @model : String,
            @prompt_caching : Bool = false,
            @automatic_caching : Bool = false,
            @automatic_caching_ttl : CacheTtl? = nil,
            @strict_tools : Bool = false,
          )
            @default_max_tokens = @provider.dialect.default_max_tokens(@model)
          end

          # The provider the dialect names, the model, and what the model
          # composes: constrained output decoding does not suppress strict tool
          # calls, and the models that answer a forced tool choice with a 400
          # say so.
          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(@provider.dialect.name)
              .model(@model)
              .capabilities(
                Crig::Wire::Capabilities.completion(
                  Crig::Completion::ProviderCapabilities.new
                    .with_native_output_tool_composition(true)
                    .with_forced_tool_choice_rejected(
                      Anthropic.rejects_forced_tool_choice?(@model)
                    )
                )
              )
          end

          def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
            if mode.streaming?
              raise Crig::EncodeError.request(
                "the Messages stream decoder is not ported yet, so a streamed request is refused"
              )
            end

            body = body(request)

            # Crystal's request carries the request target; the host lives with
            # the transport that opens the connection.
            url = URI.parse("#{@provider.base_url}/v1/messages")
            http_request = HTTP::Request.new("POST", url.request_target)
            http_request.headers["Content-Type"] = "application/json"
            @provider.headers.each { |name, value| http_request.headers[name] = value }

            Crig::Wire::Encoded.new(
              http_request,
              Crig::HttpClient::Framing::Whole,
              request_id_header: @provider.dialect.request_id_header,
              route: "/v1/messages",
              body: Crig::Wire::Body.new(body.to_json_value.to_json.to_slice),
            )
          end

          # The decoder for one reply from this dialect.
          def decoder : Crig::Wire::Decoder(Op, MessagesEvent, Frame, Writer)
            MessagesDecoder.new(@provider.dialect.name)
          end

          # The typed body, with the default `max_tokens` applied.
          private def body(request : Op::Request) : Crig::Providers::Anthropic::AnthropicCompletionRequest
            prepared = if request.max_tokens.nil?
                         if max_tokens = @default_max_tokens
                           Crig::Completion::Request::CompletionRequest.new(
                             request.chat_history,
                             model: request.model,
                             preamble: request.preamble,
                             documents: request.documents,
                             tools: request.tools,
                             temperature: request.temperature,
                             max_tokens: max_tokens.to_i64,
                             tool_choice: request.tool_choice,
                             additional_params: request.additional_params,
                             output_schema: request.output_schema,
                           )
                         else
                           raise Crig::EncodeError.request("`max_tokens` must be set for Anthropic")
                         end
                       else
                         request
                       end

            Crig::Providers::Anthropic::AnthropicCompletionRequest.from_params(
              Crig::Providers::Anthropic::AnthropicRequestParams.new(
                @model,
                prepared,
                @prompt_caching,
                @strict_tools,
                @automatic_caching,
                @automatic_caching_ttl,
              )
            )
          end
        end
      end
    end
  end
end
