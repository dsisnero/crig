require "json"
require "http/client"
require "../../wire/wire"
require "../../wire/encoded"
require "../../wire/descriptor"
require "../../wire/document"
require "../../wire/mode"
require "../../completion/request"
require "../openai/config"
require "../openai/wire/route/open_ai_wire"
require "../copilot"

module Crig
  module Providers
    module Copilot
      # A completion wire with Copilot's conversation intent and editor
      # envelope (upstream `providers/copilot/wire.rs::CopilotWire`).
      #
      # The route's own wire is stored, not rebuilt: `nil` would rebuild it per
      # call, and the configuration a host stored would stop being the one that
      # sends. Payload handling is the stored wire's; only the request envelope
      # is overridden, even when the stored wire's dialect names another one.
      class CopilotWire
        include Crig::Wire::Wire
        include Crig::Wire::Document::Reassembling(Crig::HttpClient::WireFrame)

        alias Op = Crig::Operation::Completion
        alias Frame = Crig::HttpClient::WireFrame
        alias Payload = Crig::Wire::Encoded

        # The route's wire, pointed at Copilot.
        getter wire : OpenAI::Wire::OpenAiWire
        # The conversation intent this turn declares (`openai-intent`).
        getter intent : Intent

        def initialize(@wire : OpenAI::Wire::OpenAiWire, @intent : Intent = Intent::Panel)
        end

        # Declare `intent` in the `openai-intent` header.
        def with_intent(intent : Intent) : self
          self.class.new(@wire, intent)
        end

        # Declare the generic chat-panel conversation semantics.
        def with_panel_intent : self
          with_intent(Intent::Panel)
        end

        # Declare the edit-oriented conversation semantics.
        def with_edits_intent : self
          with_intent(Intent::Edits)
        end

        # Sanitize tool schemas for strict mode on whichever route answers. The
        # shared Responses constructor already enables this for Copilot, so this
        # is the chat route's opt-in.
        def with_strict_tools : self
          self.class.new(@wire.with_strict_tools, @intent)
        end

        # Serialize tool-result content as arrays: a chat-completions shape, so
        # a no-op on the Responses route.
        def with_tool_result_array_content : self
          self.class.new(@wire.with_tool_result_array_content, @intent)
        end

        # This wire with `api_key` as its credential: a stored wire reloads
        # without one, so a host supplies it again (upstream mutates the stored
        # provider's `api_key`).
        def with_api_key(api_key : String | Crig::Wire::Secret) : self
          self.class.new(@wire.with_api_key(api_key), @intent)
        end

        # The configuration this wire speaks to.
        def provider : OpenAI::OpenAIConfig
          @wire.provider
        end

        # The model this wire addresses.
        def model : String
          @wire.model
        end

        def describe : Crig::Wire::Descriptor
          @wire.describe
        end

        # The payload to send, with the editor envelope stamped after the shared
        # authentication step. Every editor header is stated once: a header the
        # shared step already wrote is replaced, never appended to.
        def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
          intent = @intent
          @wire.with_headers do |provider, prepared, headers|
            provider.headers.each { |name, value| headers[name] = value }
            Copilot.default_headers(
              provider.api_key.expose,
              Copilot.request_initiator(prepared),
              Copilot.request_has_vision(prepared),
              intent,
            ).each { |name, value| headers[name] = value }
          end.encode(request, mode)
        end

        # The stored wire's decoder: both routes decode the same operation.
        def decoder : OpenAI::Wire::OpenAiDecoder
          @wire.decoder
        end

        # The stored wire's document: the route that answered rebuilds it.
        def reassembler : Crig::Wire::Document::Reassemble(Frame)
          @wire.reassembler
        end

        # The stored form: the route's wire, then the intent this turn declares.
        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field("wire") { @wire.to_json(json) }
            json.field("intent", @intent.to_stored)
          end
        end

        # The wire a stored document describes.
        def self.from_json(string : String) : self
          value = JSON.parse(string)
          stored = value["wire"]? || raise ArgumentError.new("a stored Copilot wire names its route wire")
          new(
            OpenAI::Wire::OpenAiWire.from_json(stored.to_json),
            Intent.from_stored(value["intent"]?.try(&.as_s?) || Intent::Panel.to_stored),
          )
        end
      end
    end
  end
end
