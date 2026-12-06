require "json"
require "../../../../wire/wire"
require "../../../../wire/encoded"
require "../../../../wire/descriptor"
require "../../../../wire/mode"
require "../chat/chat_wire"
require "../../responses_api/wire"
require "../route"
require "./open_ai_event"
require "./open_ai_decoder"

module Crig
  module Providers
    module OpenAI
      module Wire
        # A completion wire selected by configuration, model hook, or dialect
        # default (upstream `wire::route::OpenAiWire`).
        #
        # One object states which endpoint answers and which options apply
        # where: a route-specific option is a no-op on the other route, so a
        # caller reaches every per-route behavior through the same wire without
        # branching on the route. The route is the configuration's own
        # override, else the dialect's `model_route` hook, else the dialect's
        # static default.
        #
        # The decoder is the union [`OpenAiDecoder`], which narrows each
        # classified event to the route's own state machine.
        class OpenAiWire
          include Crig::Wire::Wire
          include Crig::Completion::Options::Mapper

          # The chosen route's answers: a route-specific option is a no-op on
          # the other route, so the routed wire asks the wire that answered.
          def map_options(
            request : Crig::Completion::Request::CompletionRequest,
            fields : Crig::Completion::Options::OptionFields,
          ) : Crig::Completion::Options::OptionMap
            @wire.map_options(request, fields)
          end

          alias Op = Crig::Operation::Completion
          alias Frame = Crig::HttpClient::WireFrame

          include Crig::Wire::Document::Reassembling(Frame)

          # The chosen route's reassembler (upstream `OpenAiReassembler`): the
          # route that answers rebuilds its own document — the
          # `chat.completion` body or the Responses `Response` — so a reply
          # folded through this wire carries the same `raw` as one folded
          # through the route directly.
          def reassembler : Crig::Wire::Document::Reassemble(Frame)
            @wire.reassembler
          end

          alias Payload = Crig::Wire::Encoded
          alias Inner = Chat::ChatWire | Responses

          # The route's own wire.
          getter wire : Inner

          # The wire for `model` on `provider`'s route: the configuration's
          # override, else the dialect's `model_route` hook, else its static
          # [`OpenAIConfig#completion_route`].
          def initialize(provider : OpenAIConfig, model : String)
            @wire = case self.class.route_for(provider, model)
                    in .chat?      then provider.chat(model)
                    in .responses? then provider.responses(model)
                    end
          end

          private def initialize(@wire : Inner)
          end

          # `wire` as a route-dispatching wire.
          def self.of(wire : Inner) : self
            new(wire)
          end

          # The route this wire speaks.
          def self.route_for(provider : OpenAIConfig, model : String) : Route
            provider.route_override ||
              provider.dialect.quirks.hooks.try(&.model_route).try(&.call(model)) ||
              provider.completion_route
          end

          # The endpoint this wire speaks to.
          def route : Route
            case @wire
            in Chat::ChatWire then Route::Chat
            in Responses      then Route::Responses
            end
          end

          # The configuration this wire speaks to.
          def provider : OpenAIConfig
            @wire.provider
          end

          # The model this wire addresses.
          def model : String
            @wire.model
          end

          def describe : Crig::Wire::Descriptor
            @wire.describe
          end

          def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
            @wire.encode(request, mode)
          end

          # A host envelope replaces the dialect hook on either selected route.
          def with_headers(&envelope : OpenAIConfig, Crig::Completion::Request::CompletionRequest, HTTP::Headers -> Nil) : self
            self.class.of(@wire.with_headers(&envelope))
          end

          # The chosen route's decoder, behind the union event.
          def decoder : OpenAiDecoder
            case wire = @wire
            in Chat::ChatWire then OpenAiDecoder.chat(wire.decoder)
            in Responses      then OpenAiDecoder.responses(wire.decoder)
            end
          end

          # Sanitize tool schemas for OpenAI's strict mode on whichever route
          # this is.
          def with_strict_tools : self
            self.class.of(@wire.with_strict_tools)
          end

          # Serialize tool-result content as arrays: a chat-completions shape,
          # so a no-op on the Responses route, whose request has one content
          # encoding.
          def with_tool_result_array_content : self
            self.class.of(on_chat(&.with_tool_result_array_content))
          end

          # This wire with `api_key` as its credential: a stored wire reloads
          # without one, so a host supplies it again.
          def with_api_key(api_key : String | Crig::Wire::Secret) : self
            case wire = @wire
            in Chat::ChatWire then self.class.of(wire.with_api_key(api_key))
            in Responses      then self.class.of(wire.with_api_key(api_key))
            end
          end

          # Ask the provider to cache the prompt: an OpenRouter `cache_control`
          # on the chat body, so a no-op on the Responses route.
          def with_prompt_caching : self
            self.class.of(on_chat(&.with_prompt_caching))
          end

          # Add a provider-side tool to every request: a Responses shape, so a
          # no-op on the chat route, which carries no wire-level tools.
          def with_tool(tool : ResponsesToolDefinition) : self
            self.class.of(on_responses(&.with_tool(tool)))
          end

          # Add provider-side tools to every request: a no-op on the chat
          # route, which carries no wire-level tools.
          def with_tools(tools : Enumerable(ResponsesToolDefinition)) : self
            self.class.of(on_responses(&.with_tools(tools)))
          end

          # Put Rig's system instructions somewhere other than the dialect's
          # default placement: a no-op on the chat route, where a system message
          # has one place to go.
          def with_system_instructions_placement(placement : SystemInstructionsPlacement) : self
            self.class.of(on_responses { |wire| wire.with_system_instructions_placement(placement) })
          end

          # Send Rig's system instructions as `system` messages in `input`: a
          # no-op on the chat route, which sends them that way already.
          def with_system_instructions_as_messages : self
            self.class.of(on_responses(&.with_system_instructions_as_messages))
          end

          # Apply a chat-route option; the Responses route is left as it is.
          private def on_chat(& : Chat::ChatWire -> Chat::ChatWire) : Inner
            case wire = @wire
            in Chat::ChatWire then yield wire
            in Responses      then wire
            end
          end

          # Apply a Responses-route option; the chat route is left as it is.
          private def on_responses(& : Responses -> Responses) : Inner
            case wire = @wire
            in Chat::ChatWire then wire
            in Responses      then yield wire
            end
          end

          # The stored form (upstream's derived serde): the route's own wire
          # under the route's name.
          def to_json(json : JSON::Builder) : Nil
            json.object do
              case wire = @wire
              in Chat::ChatWire
                json.field("Chat") { wire.to_json(json) }
              in Responses
                json.field("Responses") { wire.to_json(json) }
              end
            end
          end

          # The wire a stored document describes.
          def self.from_json(string : String) : self
            value = JSON.parse(string)
            if chat = value["Chat"]?
              of(Chat::ChatWire.from_json(chat.to_json))
            elsif responses = value["Responses"]?
              of(Responses.from_json(responses.to_json))
            else
              raise ArgumentError.new("a stored OpenAI wire names its route")
            end
          end
        end
      end
    end
  end
end
