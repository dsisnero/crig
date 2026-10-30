require "http/client"
require "json"
require "./quirks"
require "./output_cap"
require "./event"
require "./stream_decoder"
require "./mistral_body"
require "./deepseek_body"
require "./openrouter_body"
require "../sub_route"
require "../../completion"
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

            alias Op = Crig::Operation::Completion
            alias Frame = Crig::HttpClient::WireFrame
            alias Payload = Crig::Wire::Encoded

            # The provider descriptor name (`"openai"`), as records and
            # telemetry name it, and the reasoning issuer this dialect owns.
            getter provider : String
            # The model this wire addresses.
            getter model : String
            # What the dialect adds to the shared shape.
            getter quirks : Quirks
            # Where the dialect's API lives, without the endpoint path.
            getter base_url : String
            # Whether tool schemas are sanitized for strict mode.
            getter? strict_tools : Bool
            # Whether tool-result content serializes as arrays.
            getter? tool_result_array_content : Bool
            # Headers the host adds to every request (authentication,
            # identity). The wire adds none of its own beyond the content
            # type.
            getter headers : Hash(String, String)
            # The reply header carrying the provider's transport request id,
            # when the dialect reports one.
            getter request_id_header : String?
            # Whether the request asks the provider to cache the prompt
            # (OpenRouter's ephemeral `cache_control` on the system prompt).
            getter? prompt_caching : Bool
            # The backend the router forwards to, which decides how a model is
            # addressed (Hugging Face's Fireworks sub-provider qualifies it).
            getter sub_route : Crig::Providers::OpenAI::Wire::SubRoute
            # The `api-version` an Azure deployment target carries. Empty for
            # a dialect that does not version its endpoints.
            getter api_version : String

            def initialize(
              @provider : String,
              @model : String,
              @base_url : String = Crig::Providers::OpenAI::OPENAI_API_BASE_URL,
              @quirks : Quirks = Quirks.openai,
              @strict_tools : Bool = false,
              @tool_result_array_content : Bool = false,
              @headers : Hash(String, String) = {} of String => String,
              @request_id_header : String? = nil,
              @prompt_caching : Bool = false,
              @sub_route : Crig::Providers::OpenAI::Wire::SubRoute = Crig::Providers::OpenAI::Wire::SubRoute.default,
              @api_version : String = "",
            )
            end

            # What a runtime accounts for about this endpoint. Structured
            # output composes with tools exactly where the dialect maps an
            # `output_schema` to `response_format`.
            def describe : Crig::Wire::Descriptor
              Crig::Wire::Descriptor.new(@provider)
                .model(@model)
                .capabilities(
                  Crig::Wire::Capabilities.completion(
                    Crig::Completion::ProviderCapabilities.new
                      .with_native_output_tool_composition(@quirks.supports_response_format?)
                  )
                )
            end

            # The request to send for `request` in `mode`.
            #
            # A request into a dialect that does not accept provider file ids
            # is refused here, before anything is sent: dropping the document
            # would turn a legible local error into an opaque gateway 400.
            def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
              self.class.refuse_file_ids!(request) unless @quirks.accepts_file_ids?

              params = Crig::Providers::OpenAI::Chat::OpenAIRequestParams.new(
                @model,
                request,
                @strict_tools,
                @tool_result_array_content,
                @quirks.supports_image_tool_results?,
                @quirks.supports_response_format?,
                @quirks.response_format_with_tools?,
                gateway: @provider,
                upstream_reasoning_issuer: @quirks.upstream_reasoning_issuer?,
                supports_tools: @quirks.supports_tools?,
              )
              typed = Crig::Providers::OpenAI::Chat::CompletionRequest.from_openai_request_params(params)
              typed = prepare(typed)
              body = typed.to_body(modern_output_cap?(typed.model))
              body = stream_body(body) if mode.streaming?
              body = finalize_body(body)

              # Crystal's request carries the request target; the host lives
              # with the transport that opens the connection.
              http_request = HTTP::Request.new("POST", URI.parse(uri).request_target)
              http_request.headers["Content-Type"] = "application/json"
              @headers.each { |name, value| http_request.headers[name] = value }

              Crig::Wire::Encoded.new(
                http_request,
                mode.streaming? ? Crig::HttpClient::Framing::Sse : Crig::HttpClient::Framing::Whole,
                request_id_header: @request_id_header,
                route: @quirks.completion_path,
                body: Crig::Wire::Body.new(body.to_json.to_slice),
              )
            end

            # The decoder for one reply from this dialect.
            def decoder : Crig::Wire::Decoder(Op, ChatEvent, Frame, Writer)
              StreamDecoder.new(@provider, @quirks)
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
              raise Crig::Completion::CompletionError.invalid_request(
                "Provider file IDs are not supported for OpenRouter document inputs"
              )
            end

            # Apply the dialect's typed rewrite before the body is built
            # (upstream `Chat::prepare`): a field the dialect renames or
            # rejects is changed here, while the request is still typed.
            private def prepare(typed : Crig::Providers::OpenAI::Chat::CompletionRequest) : Crig::Providers::OpenAI::Chat::CompletionRequest
              case @quirks.rewrite
              in .none?, .mistral?, .deep_seek?, .open_router?, .perplexity?, .hyperbolic?
                typed
              in .groq_compound_tools?
                fold_groq_native_tools(typed)
                strip_assistant_reasoning(typed)
              in .mira?
                # The gateway rejects pass-through parameters.
                Crig::Providers::OpenAI::Chat::CompletionRequest.new(
                  typed.model,
                  typed.messages,
                  typed.tools,
                  typed.tool_choice,
                  typed.temperature,
                  typed.max_tokens,
                  nil,
                )
              in .llama_cpp?
                refuse_llamacpp_tool_choice(typed)
                typed
              in .moonshot?
                steer_moonshot_tool_choice(typed)
              in .hugging_face_router?
                qualify_huggingface_model(typed)
              end
            end

            # Apply the dialect's body rewrite after the streaming parameters
            # are merged (upstream `Chat::finalize`).
            private def finalize_body(body : JSON::Any) : JSON::Any
              case @quirks.rewrite
              in .none?, .groq_compound_tools?, .llama_cpp?, .moonshot?, .hugging_face_router?
                body
              in .mistral?
                MistralBody.apply(body)
              in .deep_seek?
                DeepSeekBody.apply(body)
              in .open_router?
                OpenRouterBody.apply(body, @prompt_caching)
              in .mira?
                sanitize_plain_text_history(body, {"\n", false}, strip_names: true, merge_same_role: false)
              in .perplexity?
                sanitize_plain_text_history(body, {"\n", true}, strip_names: false, merge_same_role: true)
              in .hyperbolic?
                sanitize_plain_text_history(body, nil, strip_names: false, merge_same_role: false)
              end
            end

            # Groq rejects `reasoning_content` on an assistant message.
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
              typed : Crig::Providers::OpenAI::Chat::CompletionRequest,
            ) : Nil
              choice = typed.tool_choice
              return unless choice && choice.function?

              name = choice.name || ""
              raise Crig::Completion::CompletionError.invalid_request(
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
            private def steer_moonshot_tool_choice(
              typed : Crig::Providers::OpenAI::Chat::CompletionRequest,
            ) : Crig::Providers::OpenAI::Chat::CompletionRequest
              choice = typed.tool_choice
              return typed unless choice

              if choice.function?
                raise Crig::Completion::CompletionError.invalid_request(
                  "Moonshot does not support forcing a specific tool"
                )
              end
              return typed unless choice.required?

              messages = typed.messages.dup
              messages << Crig::Providers::OpenAI::Chat::Message.user(
                Crig::OneOrMany(Crig::Providers::OpenAI::Chat::UserContent).one(
                  Crig::Providers::OpenAI::Chat::UserContent.text(
                    "Please select a tool to handle the current issue."
                  )
                )
              )
              Crig::Providers::OpenAI::Chat::CompletionRequest.new(
                typed.model,
                messages,
                typed.tools,
                Crig::Providers::OpenAI::Chat::ToolChoice.auto,
                typed.temperature,
                typed.max_tokens,
                typed.additional_params,
              )
            end

            # Some sub-providers behind the Hugging Face router (Fireworks)
            # address models through a qualified identifier in the body. The
            # rewrite reads the resolved model, so a per-request override is
            # qualified too, and only once.
            private def qualify_huggingface_model(
              typed : Crig::Providers::OpenAI::Chat::CompletionRequest,
            ) : Crig::Providers::OpenAI::Chat::CompletionRequest
              model = @sub_route.model_identifier(typed.model)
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

            # Groq's compound-system native tools arrive through
            # `additional_params.tools`; left there they would clobber the
            # function-tool array on serialization, so they are folded into
            # `compound_custom.enabled_tools`, a set keyed by tool type.
            private def fold_groq_native_tools(typed : Crig::Providers::OpenAI::Chat::CompletionRequest) : Nil
              params = typed.additional_params.try(&.as_h?)
              return unless params
              return unless params.has_key?("tools")

              raw = params["tools"]? || return
              params.delete("tools")
              native = raw.as_a? || raise Crig::Completion::CompletionError.invalid_request(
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
            # (upstream `Chat::encode_with_headers`).
            private def uri : String
              path = @quirks.completion_path
              case @quirks.routing
              in .path?
                "#{@base_url.rstrip('/')}/#{path.lstrip('/')}"
              in .azure_deployment?
                "#{@base_url.rstrip('/')}/openai/deployments/#{@model.lstrip('/')}#{path}" \
                "?api-version=#{@api_version}"
              end
            end

            # The resolved model, not the handle's, decides the spelling: a
            # per-request override changes which endpoint answers.
            private def modern_output_cap?(model : String) : Bool
              case @quirks.output_cap
              in .legacy?
                false
              in .open_ai_reasoning_families?
                Crig::Providers::OpenAI.openai_reasoning_model?(model)
              end
            end

            # Ask for a stream, and for the usage chunk a dialect reports one
            # in, preserving any stream options the caller already set.
            private def stream_body(body : JSON::Any) : JSON::Any
              body = stream_usage(body) if @quirks.stream_include_usage?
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
          end
        end
      end
    end
  end
end
