require "http/client"
require "uri"
require "./dialects"
require "./messages_decoder"
require "./messages_projection"
require "../../internal/log_target"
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
        # A streamed request adds `"stream": true` to the same body and is
        # framed as SSE; the decoder folds both shapes into the same turn.
        class Messages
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
          # TTL for the static prefix (tools and system), independent of the
          # conversation tail. `nil` inherits the top-level TTL.
          getter static_prefix_cache_ttl : CacheTtl?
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
            @static_prefix_cache_ttl : CacheTtl? = nil,
            default_max_tokens : Int32? = nil,
          )
            @default_max_tokens = default_max_tokens || @provider.dialect.default_max_tokens(@model)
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
            body = body(request)
            body = stream_body(body) if mode.streaming?
            Crig::Providers::Internal.trace_json(
              Crig::Providers::Internal::LogTarget::Completions,
              "Anthropic completion request",
              body,
            )

            # Crystal's request carries the request target; the host lives with
            # the transport that opens the connection.
            url = URI.parse("#{@provider.base_url}/v1/messages")
            http_request = HTTP::Request.new("POST", url.request_target)
            http_request.headers["Content-Type"] = "application/json"
            @provider.headers.each { |name, value| http_request.headers[name] = value }

            Crig::Wire::Encoded.new(
              http_request,
              mode.streaming? ? Crig::HttpClient::Framing::Sse : Crig::HttpClient::Framing::Whole,
              request_id_header: @provider.dialect.request_id_header,
              route: "/v1/messages",
              body: Crig::Wire::Body.new(body.to_json.to_slice),
              projection: MessagesProjection::PROJECT,
            )
          end

          # The decoder for one reply from this dialect.
          def decoder : Crig::Wire::Decoder(Op, MessagesEvent, Frame, Writer)
            MessagesDecoder.new(@provider.dialect.name)
          end

          # The stored form (upstream's derive): the configuration, the model,
          # the dialect-derived `max_tokens` default, and the caching
          # vocabulary. An absent TTL keeps its key, written as null.
          def to_json(json : JSON::Builder) : Nil
            json.object do
              json.field("provider") { @provider.to_json(json) }
              json.field("model", @model)
              json.field("default_max_tokens", @default_max_tokens)
              json.field("prompt_caching", @prompt_caching)
              json.field("automatic_caching", @automatic_caching)
              json.field("automatic_caching_ttl", @automatic_caching_ttl.try(&.to_wire))
              json.field("static_prefix_cache_ttl", @static_prefix_cache_ttl.try(&.to_wire))
              json.field("strict_tools", @strict_tools)
            end
          end

          # The wire a stored document describes. A field this build does not
          # model is ignored, as the derive does (the provider configuration
          # inside it refuses one). A stored `default_max_tokens` of null falls
          # back to the dialect's, which is what constructing the wire does.
          def self.from_json(string : String) : self
            from_json_value(JSON.parse(string))
          end

          def self.from_json_value(value : JSON::Any) : self
            object = value.as_h
            new(
              provider: AnthropicConfig.from_json_value(object["provider"]),
              model: object["model"].as_s,
              prompt_caching: object["prompt_caching"]?.try(&.as_bool?) || false,
              automatic_caching: object["automatic_caching"]?.try(&.as_bool?) || false,
              automatic_caching_ttl: read_ttl(object["automatic_caching_ttl"]?),
              strict_tools: object["strict_tools"]?.try(&.as_bool?) || false,
              static_prefix_cache_ttl: read_ttl(object["static_prefix_cache_ttl"]?),
              default_max_tokens: object["default_max_tokens"]?.try(&.as_i?).try(&.to_i32),
            )
          end

          private def self.read_ttl(value : JSON::Any?) : CacheTtl?
            name = value.try(&.as_s?)
            return unless name

            CacheTtl.from_wire?(name) ||
              raise ArgumentError.new("unknown cache TTL `#{name}` in a stored Messages wire")
          end

          # The `max_tokens` a request without one defaults to (upstream
          # `Messages::with_default_max_tokens`).
          def with_default_max_tokens(tokens : Int32) : self
            copy(default_max_tokens: tokens)
          end

          # Enable cache breakpoints on the system prompt, the final tool and
          # the final message block (upstream `Messages::with_prompt_caching`).
          def with_prompt_caching : self
            copy(prompt_caching: true)
          end

          # Enable the provider-owned top-level breakpoint, at the API's own TTL
          # (upstream `Messages::with_automatic_caching`).
          def with_automatic_caching : self
            copy(automatic_caching: true, automatic_caching_ttl: nil)
          end

          # Automatic caching with the one-hour TTL rather than the default five
          # minutes (upstream `Messages::with_automatic_caching_1h`).
          def with_automatic_caching_1h : self
            copy(automatic_caching: true, automatic_caching_ttl: CacheTtl::OneHour)
          end

          # Request the provider's strict validation for every rig-generated
          # tool. A dialect that does not implement constrained tool schemas
          # leaves them unchanged, which the encoder decides.
          def with_strict_tools : self
            copy(strict_tools: true)
          end

          # Give the static prefix (tools and system) its own lifetime, apart
          # from the conversation tail's (upstream
          # `Messages::with_static_prefix_cache_ttl`). On its own it marks the
          # prefix without asking for a tail breakpoint.
          def with_static_prefix_cache_ttl(ttl : CacheTtl) : self
            copy(static_prefix_cache_ttl: ttl)
          end

          private def copy(
            default_max_tokens : Int32? = @default_max_tokens,
            prompt_caching : Bool = @prompt_caching,
            automatic_caching : Bool = @automatic_caching,
            automatic_caching_ttl : CacheTtl? = @automatic_caching_ttl,
            strict_tools : Bool = @strict_tools,
            static_prefix_cache_ttl : CacheTtl? = @static_prefix_cache_ttl,
          ) : self
            self.class.new(
              @provider,
              @model,
              prompt_caching: prompt_caching,
              automatic_caching: automatic_caching,
              automatic_caching_ttl: automatic_caching_ttl,
              strict_tools: strict_tools,
              static_prefix_cache_ttl: static_prefix_cache_ttl,
              default_max_tokens: default_max_tokens,
            )
          end

          # The typed body, with the default `max_tokens` applied.
          private def body(request : Op::Request) : JSON::Any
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
                # Constrained tool schemas are the dialect's to grant: a gateway
                # that does not implement them leaves rig-generated schemas
                # unchanged (upstream `strict_tools && quirks.strict_tool_schemas`).
                strict_tools_granted?,
                @automatic_caching,
                @automatic_caching_ttl,
                static_prefix_cache_ttl: @static_prefix_cache_ttl,
              )
            ).to_json_value
          end

          # Whether this wire asks for the provider's strict validation: the
          # caller asked for it *and* the dialect implements it.
          private def strict_tools_granted? : Bool
            @strict_tools && @provider.dialect.quirks.strict_tool_schemas?
          end

          # What a streamed request adds to the same body (upstream
          # `Messages::body`): `"stream": true`, and Anthropic's `tool_choice`
          # rule — the field is rejected without tools, so it is dropped then,
          # and defaulted to `auto` when tools are present.
          private def stream_body(body : JSON::Any) : JSON::Any
            object = body.as_h.dup
            object["stream"] = JSON::Any.new(true)
            if object.has_key?("tools")
              unless object.has_key?("tool_choice")
                object["tool_choice"] = JSON::Any.new({"type" => JSON::Any.new("auto")})
              end
            else
              object.delete("tool_choice")
            end
            JSON::Any.new(object)
          end
        end
      end
    end
  end
end
