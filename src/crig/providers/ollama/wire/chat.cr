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
require "./chat_document"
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
          include Crig::Completion::Options::Mapper

          # Endpoint fields from upstream providers/ollama/chat.rs::TOP_LEVEL.
          # Every other raw key belongs under options, except raw tools which
          # the shared merge hands the base separately for appending.
          private TOP_LEVEL = %w[think format keep_alive logprobs top_logprobs truncate shift]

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
          # `Wire::Reassembler`): the `/api/chat` body a stream of records adds
          # up to, rebuilt from the frames as they arrive.
          def reassembler : Crig::Wire::Document::Reassemble(Frame)
            ChatDocument.new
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
            merged = Crig::Completion::Options::FinalBody.request_params(
              self, request, Crig::Completion::Options::RawAt.split(TOP_LEVEL, "options"),
            ) do |input|
              base(request, mode, input)
            end
            http_request = @provider.request("POST", "/api/chat")
            body = merged.into_body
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

          # Keep the existing history encoder until Phase 6/10 replaces it;
          # it receives no raw layer, so no second placement can rank it here.
          private def base(request : Op::Request, mode : Crig::Wire::Mode, input : Crig::Completion::Options::BaseInput) : Hash(String, JSON::Any)
            validate_upper(input)
            typed = OllamaCompletionRequest.base_from_request(@model, request)
            body = JSON.parse(typed.to_json).as_h
            body["stream"] = JSON::Any.new(mode.streaming?)
            tools = (body["tools"]?.try(&.as_a) || [] of JSON::Any) + input.raw_tools
            body["tools"] = JSON::Any.new(tools) unless tools.empty?
            Log.warn { "Ollama has no tool choice; `tool_choice` is ignored" } if request.tool_choice
            if !tools.empty? && typed.messages.none?(&.kind.tool_result?)
              body.delete("format")
            end
            body.delete("options") if typed.options.as_h.empty?
            body
          end

          private def validate_upper(input : Crig::Completion::Options::BaseInput) : Nil
            if value = input.param("keep_alive")
              unless value.raw.is_a?(String) || value.raw.is_a?(Number)
                raise Crig::EncodeError.request("Ollama `keep_alive` must be a duration string or a number of seconds")
              end
            end
            if (value = input.param("options")) && !value.as_h?
              raise Crig::EncodeError.request("Ollama `additional_params.options` must be an object")
            end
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
