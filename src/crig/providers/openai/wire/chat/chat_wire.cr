require "http/client"
require "json"
require "./quirks"
require "./output_cap"
require "./event"
require "./stream_decoder"
require "./document"
require "./mistral_body"
require "./deepseek_body"
require "./openrouter_body"
require "./content_array_body"
require "./projection"
require "./replay_target"
require "./history_encoder"
require "../sub_route"
require "../dialects"
require "../../completion"
require "../../../internal/log_target"
require "../../../../wire/wire"
require "../../../../wire/encoded"
require "../../../../wire/descriptor"
require "../../../../wire/capabilities"
require "../../../../wire/mode"
require "../../../../completion/provider_capabilities"

module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          # The Chat Completions wire (upstream `providers::openai::wire::
          # chat::Chat`, #2538): request encoding for a dialect, and the
          # decoder that reads its replies. It touches no socket, so a host
          # can store one in config and hand it to a driver.
          #
          # The body is built through the ported unary request types, so the
          # wire and the legacy provider client emit the same request for the
          # same turn. The mode decides whether the body asks for a stream and
          # how the reply is framed; the dialect decides the output-cap
          # spelling, whether tools and structured output reach it, and
          # whether it accepts provider file ids.
          class ChatWire
            include Crig::Wire::Wire
            include Crig::Completion::Options::Mapper

            # Every option is refused until this wire's provider phase maps it
            # (Guarantee 1: no wire drops an option silently).
            def map_options(
              request : Crig::Completion::Request::CompletionRequest,
              fields : Crig::Completion::Options::OptionFields,
            ) : Crig::Completion::Options::OptionMap
              if provider_name == "cohere"
                return Crig::Providers::Cohere::Wire::NativeOptions.map(@model, request, fields, false)
              end
              if provider_name == "ollama"
                return Crig::Providers::Ollama::Wire::ChatOptions.map(fields, false)
              end
              refuse_unmapped_options(fields, describe.name)
            end

            alias Op = Crig::Operation::Completion
            alias Frame = Crig::HttpClient::WireFrame

            include Crig::Wire::Document::Reassembling(Frame)

            # The `chat.completion` body this wire's frames rebuild (upstream
            # `Wire::Reassembler`), so a streamed reply's `raw` is the body a
            # unary reply's bytes are — on every Chat dialect.
            def reassembler : Crig::Wire::Document::Reassemble(Frame)
              ChatDocument.new(quirks)
            end

            alias Payload = Crig::Wire::Encoded

            # Which provider, and how to reach it. Everything that is not the
            # model or this wire's own options — the credential header, the
            # base URL, the quirks, the endpoint path, the request-id header
            # and the Azure deployment routing — is the configuration's, so a
            # stored configuration rebuilds the same wire (upstream's shape).
            getter provider : OpenAIConfig
            # The model this wire addresses.
            getter model : String
            # Whether tool schemas are sanitized for strict mode.
            getter? strict_tools : Bool
            # Whether tool-result content serializes as arrays.
            getter? tool_result_array_content : Bool
            # Whether the request asks the provider to cache the prompt
            # (OpenRouter's ephemeral `cache_control` on the system prompt).
            getter? prompt_caching : Bool
            # Headers a wrapping host stamps onto the request, after the
            # configuration's own (a gateway's editor envelope). Not part of
            # the stored form: upstream passes these through an
            # `encode_with_headers` closure, and a session token is a
            # credential.
            getter headers : Hash(String, String)
            # The envelope this wire applies when a wrapping host owns it.
            # Another host's envelope replaces the dialect's rather than adding
            # to it, which is what upstream's `encode_with_headers` closure
            # states. Nil applies the configuration's own envelope (authentication,
            # identity and the dialect's `completion_envelope` hook).
            getter envelope : Proc(OpenAIConfig, Crig::Completion::Request::CompletionRequest, HTTP::Headers, Nil)?

            def initialize(
              @provider : OpenAIConfig,
              @model : String,
              @strict_tools : Bool = false,
              @tool_result_array_content : Bool = false,
              @prompt_caching : Bool = false,
              @headers : Hash(String, String) = {} of String => String,
              @envelope : Proc(OpenAIConfig, Crig::Completion::Request::CompletionRequest, HTTP::Headers, Nil)? = nil,
            )
            end

            # The provider descriptor name (`"openai"`), as records and
            # telemetry name it, and the reasoning issuer this dialect owns.
            def provider_name : String
              @provider.dialect.name
            end

            # Where the dialect's API lives, without the endpoint path.
            def base_url : String
              @provider.base_url
            end

            # What the dialect adds to the shared shape.
            def quirks : Quirks
              @provider.dialect.quirks.chat
            end

            # The reply header carrying the provider's transport request id,
            # when the dialect reports one.
            def request_id_header : String?
              @provider.dialect.request_id_header
            end

            # The backend the router forwards to, which decides how a model is
            # addressed (Hugging Face's Fireworks sub-provider qualifies it).
            def sub_route : Crig::Providers::OpenAI::Wire::SubRoute
              @provider.sub_route || Crig::Providers::OpenAI::Wire::SubRoute.default
            end

            # What a runtime accounts for about this endpoint. Structured
            # output composes with tools exactly where the dialect maps an
            # `output_schema` to `response_format`.
            def describe : Crig::Wire::Descriptor
              descriptor = Crig::Wire::Descriptor.new(provider_name)
                .model(@model)
                .capabilities(
                  Crig::Wire::Capabilities.completion(
                    Crig::Completion::ProviderCapabilities.new
                      .with_native_output_tool_composition(quirks.supports_response_format?)
                  )
                )
                # The typed-options route this wire reads beside the shared
                # section (upstream `ReplayTarget::api`): Chat Completions on every
                # OpenAI-compatible dialect. The extension's Chat section is keyed
                # by the same name; the two are asserted together in
                # `spec/crig/providers/openai/extension_spec.cr`.
                .api("openai.chat")
              target = replay_target
              target ? descriptor.replay(target) : descriptor
            end

            # The dialects whose P6 target policy has landed. Upstream implements
            # `ReplayTarget` for every `Chat`; the port adopts one dialect per
            # slice, so the rest keep their registered legacy history path until
            # their own adopter lands.
            ADOPTED_DIALECTS = {
              Dialects::OPENAI.name,
              Dialects::AZURE.name,
              Dialects::XAI.name,
              Dialects::TOGETHER.name,
              Dialects::VENICE.name,
              Dialects::DOUBLEWORD.name,
              Dialects::COPILOT.name,
              Dialects::ZAI.name,
              Dialects::MINIMAX.name,
              Dialects::XIAOMIMIMO.name,
              Dialects::MISTRAL.name,
              Dialects::DEEPSEEK.name,
              Dialects::OPENROUTER.name,
              Dialects::PERPLEXITY.name,
              Dialects::HYPERBOLIC.name,
              Dialects::GROQ.name,
              Dialects::MIRA.name,
              Dialects::LLAMACPP.name,
              Dialects::MOONSHOT.name,
              Dialects::HUGGINGFACE.name,
              Dialects::OLLAMA.name,
              Dialects::COHERE.name,
            }

            # The adopted dialect's policy. Upstream implements it for every
            # `Chat`. A dialect adopts once both its preparation and native body
            # policy are ready. Nontrivial typed branches and the explicit old
            # Hyperbolic rewrite tag keep their registered compatibility path;
            # Hyperbolic's configured dialect now inherits the pinned no-op.
            def replay_target : ReplayTarget?
              ReplayTarget.new(self) if native_history_ready? && ADOPTED_DIALECTS.includes?(provider_name)
            end

            # Whether preparation and the selected body policy support native
            # history instead of a retained typed compatibility contract.
            private def native_history_ready? : Bool
              case quirks.rewrite
              in .none?, .mistral?, .deep_seek?, .open_router?, .perplexity?, .mira?, .llama_cpp?, .moonshot?, .hugging_face_router?, .ollama?
                true
              in .groq_compound_tools?, .hyperbolic?
                false
              end
            end

            # The request to send for `request` in `mode`.
            #
            # A request into a dialect that does not accept provider file ids
            # is refused here, before anything is sent: dropping the document
            # would turn a legible local error into an opaque gateway 400.
            def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
              # Crystal's request carries the request target; the host lives
              # with the transport that opens the connection.
              http_request = HTTP::Request.new("POST", URI.parse(uri).request_target)
              http_request.headers["Content-Type"] = "application/json"
              apply_envelope(request, http_request.headers)

              self.class.refuse_file_ids!(request) unless quirks.accepts_file_ids?

              params = Crig::Providers::OpenAI::Chat::OpenAIRequestParams.new(
                @model,
                request,
                @strict_tools,
                @tool_result_array_content,
                quirks.supports_image_tool_results?,
                quirks.supports_response_format?,
                quirks.response_format_with_tools?,
                gateway: provider_name,
                upstream_reasoning_issuer: quirks.upstream_reasoning_issuer?,
                supports_tools: quirks.supports_tools?,
                reasoning_details: quirks.reasoning_details?,
              )
              if target = replay_target
                has_result = request.chat_history.any? { |message| message.content.any? { |part| part.is_a?(Crig::Completion::UserContent) && part.kind.tool_result? } }
                typed = Crig::Providers::OpenAI::Chat::CompletionRequest.from_converted_history(params, request, ([] of Crig::Providers::OpenAI::Chat::Message), has_result, native_tools: true, ignore_additional_params: quirks.rewrite.mira?)
                typed = qualify_huggingface_model(typed) if quirks.rewrite.hugging_face_router?
                messages = HistoryEncoder.new(target).messages(request, ignore_raw_tools: quirks.rewrite.mira?, encoded_model: typed.model)
                body = typed.to_body(modern_output_cap?(typed.model), messages)
              else
                typed = Crig::Providers::OpenAI::Chat::CompletionRequest.from_openai_request_params(params)
                typed = prepare(typed)
                body = typed.to_body(modern_output_cap?(typed.model))
              end
              body = stream_body(body) if mode.streaming?
              body = finalize_body(body)
              if {"cohere", "ollama"}.includes?(provider_name)
                base_body = body.as_h
                merged = Crig::Completion::Options::FinalBody.request_params(self, request) { |_input| base_body }
                body = JSON.parse(merged.into_body)
              end
              Crig::Providers::Internal.trace_json(
                Crig::Providers::Internal::LogTarget::Completions,
                "OpenAI Chat Completions request",
                body,
              )

              Crig::Wire::Encoded.new(
                http_request,
                mode.streaming? ? Crig::HttpClient::Framing::Sse : Crig::HttpClient::Framing::Whole,
                request_id_header: request_id_header,
                route: quirks.completion_path,
                body: Crig::Wire::Body.new(body.to_json.to_slice),
                projection: Projection::PROJECT,
              )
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

            # The decoder for one reply from this dialect.
            def decoder : Crig::Wire::Decoder(Op, ChatEvent, Frame, Writer)
              StreamDecoder.new(quirks)
            end

            # Refuse a document or image that is only a provider file id
            # (upstream `refuse_file_ids`). The message names OpenRouter, the
            # dialect the refusal was written for; it is the only dialect on
            # this wire that rejects file ids.
            def self.refuse_file_ids!(request : Crig::Operation::Completion::Request) : Nil
              request.chat_history.each do |message|
                next unless message.role.user?

                message.content.each do |part|
                  next unless content = part.as?(Crig::Completion::UserContent)

                  case content.kind
                  in .document?
                    document = content.document
                    refuse_file_id! if document && document.data.kind.file_id?
                  in .image?
                    image = content.image
                    refuse_file_id! if image && image.data.kind.file_id?
                  in .text?, .audio?, .video?, .tool_result?
                  end
                end
              end
            end

            private def self.refuse_file_id! : Nil
              raise Crig::EncodeError.request(
                "Provider file IDs are not supported for OpenRouter document inputs"
              )
            end

            # Sanitize tool schemas for strict mode and send `strict: true`.
            def with_strict_tools : self
              copy(strict_tools: true)
            end

            # Serialize tool-result content as arrays.
            def with_tool_result_array_content : self
              copy(tool_result_array_content: true)
            end

            # Ask the provider to cache the prompt.
            def with_prompt_caching : self
              copy(prompt_caching: true)
            end

            # Stamp a host's own headers onto every request this wire builds,
            # after the configuration's (a gateway's editor envelope). The
            # wrapper owns the whole envelope, so the dialect's
            # `completion_envelope` does not also run.
            def with_headers(headers : Hash(String, String)) : self
              host = headers
              copy(
                headers: headers,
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

            # Apply the dialect's typed rewrite before the body is built
            # (upstream `Chat::prepare`): a field the dialect renames or
            # rejects is changed here, while the request is still typed.
            private def prepare(typed : Crig::Providers::OpenAI::Chat::CompletionRequest) : Crig::Providers::OpenAI::Chat::CompletionRequest
              case quirks.rewrite
              in .none?, .mistral?, .deep_seek?, .open_router?, .perplexity?, .hyperbolic?, .mira?, .llama_cpp?, .moonshot?, .ollama?
                typed
              in .groq_compound_tools?
                fold_groq_native_tools(typed)
                strip_assistant_reasoning(typed)
              in .hugging_face_router?
                qualify_huggingface_model(typed)
              end
            end

            # Apply the dialect's body rewrite after the streaming parameters
            # are merged (upstream `Chat::finalize`).
            private def finalize_body(body : JSON::Any) : JSON::Any
              case quirks.rewrite
              in .none?, .groq_compound_tools?, .hugging_face_router?
                body
              in .ollama?
                if key = %w[num_ctx options].find { |key| body.as_h.has_key?(key) }
                  raise Crig::EncodeError.request("Ollama's OpenAI-compatible API ignores `#{key}`; send it through the native route (`Ollama::native_completion`)")
                end
                body
              in .mistral?
                replay_target ? MistralBody.finalize(body) : MistralBody.apply(body)
              in .deep_seek?
                DeepSeekBody.apply(body)
              in .open_router?
                if replay_target
                  # The pinned native rewrite is a no-op. Keep only the legacy
                  # cache knob's marker until its Phase 11 mapping/retirement.
                  @prompt_caching ? OpenRouterBody.cache(body) : body
                else
                  OpenRouterBody.apply(body, @prompt_caching)
                end
              in .llama_cpp?
                refuse_llamacpp_tool_choice(body)
                body
              in .moonshot?
                steer_moonshot_tool_choice(body)
              in .mira?
                ContentArrayBody.apply(body, all_parts: true)
              in .perplexity?
                if replay_target
                  ContentArrayBody.apply(body)
                else
                  sanitize_plain_text_history(body, {"\n", true}, strip_names: false, merge_same_role: true)
                end
              in .hyperbolic?
                sanitize_plain_text_history(body, nil, strip_names: false, merge_same_role: false)
              end
            end

            # Legacy Groq custom policy; configured v0.44 Groq replays native
            # reasoning unchanged. Phase 11 retires this compatibility helper.
            private def strip_assistant_reasoning(
              typed : Crig::Providers::OpenAI::Chat::CompletionRequest,
            ) : Crig::Providers::OpenAI::Chat::CompletionRequest
              messages = typed.messages.map(&.without_reasoning)
              Crig::Providers::OpenAI::Chat::CompletionRequest.new(
                typed.model,
                messages,
                typed.tools,
                typed.tool_choice,
                typed.temperature,
                typed.max_tokens,
                typed.additional_params,
              )
            end

            # `llama-server` accepts only `auto`, `none` or `required` for
            # `tool_choice` and silently treats anything else as `auto`, so a
            # request forcing one function would answer with whichever tool the
            # model picked. Refuse it rather than send a choice that is ignored.
            private def refuse_llamacpp_tool_choice(
              body : JSON::Any,
            ) : Nil
              name = body.as_h?.try(&.["tool_choice"]?).try(&.as_h?).try(&.["function"]?).try(&.as_h?).try(&.["name"]?).try(&.as_s?)
              return unless name
              raise Crig::EncodeError.request(
                "llama.cpp cannot force a specific tool: `llama-server` accepts only " \
                "`auto`, `none` or `required` for tool_choice and silently treats " \
                "anything else as `auto`, so requesting `#{name}` would return whichever " \
                "tool the model picked. Use `ToolChoice::Required` to force a call, or " \
                "advertise only `#{name}` in `tools`."
              )
            end

            # Moonshot takes only `auto`/`none`: forcing one specific tool has
            # no workaround, and `required` is steered with an extra user turn,
            # so it reaches the model as a request rather than a rule it
            # ignores.
            private def steer_moonshot_tool_choice(body : JSON::Any) : JSON::Any
              map = body.as_h? || return body
              choice = map["tool_choice"]?
              name = choice.try(&.as_h?).try(&.["function"]?).try(&.as_h?).try(&.["name"]?).try(&.as_s?)
              if name
                raise Crig::EncodeError.request("Moonshot does not support forcing a specific tool")
              end
              return body unless choice.try(&.as_s?) == "required"

              map["tool_choice"] = JSON::Any.new("auto")
              if messages = map["messages"]?.try(&.as_a?)
                messages << JSON::Any.new({"role" => JSON::Any.new("user"), "content" => JSON::Any.new("Please select a tool to handle the current issue.")})
              end
              body
            end

            # Some sub-providers behind the Hugging Face router (Fireworks)
            # address models through a qualified identifier in the body. The
            # rewrite reads the resolved model, so a per-request override is
            # qualified too, and only once.
            private def qualify_huggingface_model(
              typed : Crig::Providers::OpenAI::Chat::CompletionRequest,
            ) : Crig::Providers::OpenAI::Chat::CompletionRequest
              model = sub_route.model_identifier(typed.model)
              return typed if model == typed.model

              Crig::Providers::OpenAI::Chat::CompletionRequest.new(
                model,
                typed.messages,
                typed.tools,
                typed.tool_choice,
                typed.temperature,
                typed.max_tokens,
                typed.additional_params,
              )
            end

            # Legacy Groq custom policy (not the configured v0.44 default).
            # Compound-system native tools arrive through
            # `additional_params.tools`; left there they would clobber the
            # function-tool array on serialization, so they are folded into
            # `compound_custom.enabled_tools`, a set keyed by tool type.
            private def fold_groq_native_tools(typed : Crig::Providers::OpenAI::Chat::CompletionRequest) : Nil
              params = typed.additional_params.try(&.as_h?)
              return unless params
              return unless params.has_key?("tools")

              raw = params["tools"]? || return
              params.delete("tools")
              native = raw.as_a? || raise Crig::EncodeError.request(
                "Groq `additional_params.tools` must be an array of native tool objects"
              )

              # A caller's `compound_custom` is extended, not replaced; a
              # value of the wrong shape leaves the native tools out, as
              # upstream's entry/as-object probes do.
              if existing_custom = params["compound_custom"]?
                custom = existing_custom.as_h? || return
              else
                custom = {} of String => JSON::Any
                params["compound_custom"] = JSON::Any.new(custom)
              end

              if existing_enabled = custom["enabled_tools"]?
                enabled = existing_enabled.as_a? || return
              else
                enabled = [] of JSON::Any
                custom["enabled_tools"] = JSON::Any.new(enabled)
              end

              native.each do |tool|
                kind = tool["type"]?.try(&.as_s?)
                already_enabled = enabled.any? { |existing| existing["type"]?.try(&.as_s?) == kind }
                enabled << tool unless already_enabled
              end
            end

            # A dialect that takes only plain text turns drops the tool
            # exchange (and, for a gateway, the names and content arrays the
            # shared history may carry).
            private def sanitize_plain_text_history(
              body : JSON::Any,
              flatten : Tuple(String, Bool)?,
              strip_names : Bool,
              merge_same_role : Bool,
            ) : JSON::Any
              map = body.as_h? || return body
              messages = map["messages"]?.try(&.as_a?) || return body

              # A single text part serializes as a bare block; upstream always
              # sends an array, which its flattening turns into the string a
              # plain-text dialect takes.
              if flatten
                messages.each do |message|
                  fields = message.as_h?
                  next unless fields
                  block = fields["content"]?.try(&.as_h?)
                  next unless block
                  text = block["text"]?.try(&.as_s?) || block["refusal"]?.try(&.as_s?)
                  fields["content"] = JSON::Any.new(text) if text
                end
              end

              map["messages"] = JSON::Any.new(
                Crig::Providers::OpenAI::Chat.sanitize_plain_text_history(
                  messages,
                  flatten,
                  strip_names,
                  merge_same_role,
                )
              )
              body
            end

            # The target this dialect's completion endpoint answers on. Azure
            # puts the deployment in the URL and versions it with
            # `api-version`; the deployment is the handle's model, so a
            # per-request override changes the body but never the endpoint
            # (upstream `Chat::encode_with_headers`, whose deployment is the
            # wire's model).
            private def uri : String
              path = quirks.completion_path
              deployment = quirks.routing.azure_deployment? ? @model : nil
              @provider.uri(path, deployment)
            end

            # The resolved model, not the handle's, decides the spelling: a
            # per-request override changes which endpoint answers.
            private def modern_output_cap?(model : String) : Bool
              case quirks.output_cap
              in .legacy?
                false
              in .open_ai_reasoning_families?
                Crig::Providers::OpenAI.openai_reasoning_model?(model)
              end
            end

            # Ask for a stream, and for the usage chunk a dialect reports one
            # in, preserving any stream options the caller already set.
            private def stream_body(body : JSON::Any) : JSON::Any
              body = stream_usage(body) if quirks.stream_include_usage?
              Crig::JSONUtils.merge(body, JSON.parse(%({"stream":true})))
            end

            private def stream_usage(body : JSON::Any) : JSON::Any
              if options = body["stream_options"]?
                # A caller's explicit choice wins, including `false`.
                if hash = options.as_h?
                  hash["include_usage"] = JSON::Any.new(true) unless hash.has_key?("include_usage")
                end
                body
              else
                Crig::JSONUtils.merge(body, JSON.parse(%({"stream_options":{"include_usage":true}})))
              end
            end

            private def copy(
              provider : OpenAIConfig = @provider,
              model : String = @model,
              strict_tools : Bool = @strict_tools,
              tool_result_array_content : Bool = @tool_result_array_content,
              prompt_caching : Bool = @prompt_caching,
              headers : Hash(String, String) = @headers,
              envelope : Proc(OpenAIConfig, Crig::Completion::Request::CompletionRequest, HTTP::Headers, Nil)? = @envelope,
            ) : self
              ChatWire.new(
                provider: provider,
                model: model,
                strict_tools: strict_tools,
                tool_result_array_content: tool_result_array_content,
                prompt_caching: prompt_caching,
                headers: headers,
                envelope: envelope,
              )
            end

            # The stored form (upstream's derive): the configuration, the model
            # and the wire's three options. A wrapping host's headers are not
            # part of it — a session token is a credential and upstream's
            # struct has no such field.
            def to_json(json : JSON::Builder) : Nil
              json.object do
                json.field("provider") { @provider.to_json(json) }
                json.field("model", @model)
                json.field("strict_tools", @strict_tools)
                json.field("tool_result_array_content", @tool_result_array_content)
                json.field("prompt_caching", @prompt_caching)
              end
            end

            # The wire a stored document describes.
            def self.from_json(string : String) : self
              value = JSON.parse(string)
              new(
                OpenAIConfig.from_json_value(value["provider"]),
                value["model"].as_s,
                strict_tools: value["strict_tools"]?.try(&.as_bool?) || false,
                tool_result_array_content: value["tool_result_array_content"]?.try(&.as_bool?) || false,
                prompt_caching: value["prompt_caching"]?.try(&.as_bool?) || false,
              )
            end
          end
        end
      end
    end
  end
end
