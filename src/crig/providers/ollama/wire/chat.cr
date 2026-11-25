require "http/client"
require "uri"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/mode"
require "../../../operation/completion"
require "../../../completion"
require "../config"
require "../../ollama"
require "./chat_decoder"
require "../../internal/log_target"

module Crig
  module Providers
    module Ollama
      module Wire
        # Ollama's chat wire (upstream `providers/ollama/wire.rs::Chat`, #2538):
        # `POST /api/chat`, NDJSON when streamed, and the same record shape read
        # either way. The daemon answers without a message identifier, so a
        # reply's `message_id` stays unset.
        #
        # The wire holds the daemon's configuration rather than a live client, as
        # upstream's does, so a host stores one in config and hands it to a
        # driver.
        class Chat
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

          # The daemon this wire speaks to.
          getter provider : OllamaConfig
          # The model to address.
          getter model : String

          def initialize(@provider : OllamaConfig, @model : String)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(Crig::Providers::Ollama::PROVIDER_NAME)
              .model(@model)
              # The typed-options route this wire reads beside the shared section:
              # this wire speaks the native API (`/api/chat`), which is the route
              # the extension's model parameters are keyed by; the `/v1` route
              # lands with this family's provider phase. The two are asserted
              # together in `spec/crig/providers/ollama/extension_spec.cr`.
              .api("ollama.chat")
          end

          def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
            # Only reasoning Ollama issued is replayed here.
            request = request.replayable_to([Crig::Completion::Issuer.new(Crig::Providers::Ollama::ISSUER)])
            typed = OllamaCompletionRequest.from_request(@model, request)
            if mode.streaming?
              typed = OllamaCompletionRequest.new(
                typed.model,
                typed.messages,
                typed.temperature,
                typed.tools,
                true,
                typed.think,
                typed.max_tokens,
                typed.keep_alive,
                typed.format,
                typed.options,
              )
            end
            http_request = @provider.request("POST", "/api/chat")
            body = typed.to_json
            Crig::Providers::Internal.trace_json(
              Crig::Providers::Internal::LogTarget::Completions,
              "Ollama completion request",
              body,
            )
            Crig::Wire::Encoded.new(
              http_request,
              mode.streaming? ? Crig::HttpClient::Framing::Ndjson : Crig::HttpClient::Framing::Whole,
              route: "/api/chat",
              body: Crig::Wire::Body.new(body.to_slice),
            )
          end

          def decoder : ChatDecoder
            ChatDecoder.new
          end

          # The stored form (upstream's derive): the daemon's configuration and
          # the model.
          def to_json(json : JSON::Builder) : Nil
            json.object do
              json.field("provider") { @provider.to_json(json) }
              json.field("model", @model)
            end
          end

          # The wire a stored document describes.
          def self.from_json(string : String) : self
            value = JSON.parse(string)
            new(OllamaConfig.from_json(value["provider"].to_json), value["model"].as_s)
          end
        end
      end
    end
  end
end
