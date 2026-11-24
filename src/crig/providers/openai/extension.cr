require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../openai"
require "./extension/chat"
require "./extension/responses"

module Crig
  module Providers
    module OpenAI
      # OpenAI's typed request options and reply extras (upstream
      # `providers/openai/extension/`, v0.44 #2750). It lives in its own
      # `extension` module — and its route sections in `extension/` — because that
      # is the only place a typed view may live
      # (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name OpenAI's wires report and stamp on a reply.
        PROVIDER = Crig::Providers::OpenAI::Wire::Dialects::OPENAI.name
        # The request options.
        alias Options = OpenAiOptions
        # The typed view of a reply.
        alias Extras = OpenAiExtras
      end

      # OpenAI's request options: one section per route plus the shared one, so
      # one entry serves both routes (upstream `OpenAiOptions`).
      #
      # The field setters write the same field as the section setters and name
      # the route that sends it: the shared fields go to either route, the
      # Responses fields only to the Responses route, OpenAI's default. Chat-only
      # fields (`logit_bias`, `prediction`, `frequency_penalty`, `presence_penalty`,
      # ...) have no setter here, since on the default route they would be skipped
      # without an error; set them on `ChatOptions` through `#chat` for a Chat
      # Completions client. A field both routes take with different spellings,
      # such as `top_logprobs` or Chat's `logprobs`, is set on its section only. A
      # section setter replaces every field of that section set before it.
      struct OpenAiOptions
        include Crig::Completion::Options::ExtensionOptions

        # Fields both routes spell the same.
        getter shared : OpenAiShared
        # Fields only Chat Completions sends.
        getter chat : ChatOptions
        # Fields only the Responses route sends.
        getter responses : OpenAiResponsesOptions

        def initialize(
          @shared : OpenAiShared = OpenAiShared.new,
          @chat : ChatOptions = ChatOptions.new,
          @responses : OpenAiResponsesOptions = OpenAiResponsesOptions.new,
        )
        end

        # The key the request stores these options under.
        def provider : String
          Extension::PROVIDER
        end

        # These options with `chat` as the Chat Completions section.
        def chat(chat : ChatOptions) : self
          self.class.new(@shared, chat, @responses)
        end

        # These options with `shared` as the shared section.
        def shared(shared : OpenAiShared) : self
          self.class.new(shared, @chat, @responses)
        end

        # These options with `responses` as the Responses section.
        def responses(responses : OpenAiResponsesOptions) : self
          self.class.new(@shared, @chat, responses)
        end

        # Send `store` on either route (the shared `*` section).
        def store(store : Bool) : self
          self.class.new(@shared.store(store), @chat, @responses)
        end

        # Add `key: value` to `metadata` on either route.
        def metadata(key : String, value : String) : self
          self.class.new(@shared.metadata(key, value), @chat, @responses)
        end

        # Send `prompt_cache_key` on either route.
        def prompt_cache_key(key : String) : self
          self.class.new(@shared.prompt_cache_key(key), @chat, @responses)
        end

        # Send `safety_identifier` on either route.
        def safety_identifier(id : String) : self
          self.class.new(@shared.safety_identifier(id), @chat, @responses)
        end

        # Send `reasoning.summary` on the Responses route only (OpenAI's default;
        # a Chat Completions client skips it).
        def reasoning_summary(summary : ReasoningSummaryLevel) : self
          self.class.new(@shared, @chat, @responses.reasoning_summary(summary))
        end

        # Add `include` entries on the Responses route only.
        def include(entries : Array(Include)) : self
          self.class.new(@shared, @chat, @responses.include(entries))
        end

        # Send `conversation` on the Responses route only.
        def conversation(id : String) : self
          self.class.new(@shared, @chat, @responses.conversation(id))
        end

        # Send `truncation` on the Responses route only.
        def truncation(truncation : TruncationStrategy) : self
          self.class.new(@shared, @chat, @responses.truncation(truncation))
        end

        # Send `background` on the Responses route only.
        def background(background : Bool) : self
          self.class.new(@shared, @chat, @responses.background(background))
        end

        # Send `max_tool_calls` on the Responses route only.
        def max_tool_calls(max : Int32) : self
          self.class.new(@shared, @chat, @responses.max_tool_calls(max))
        end

        # The sections these options write, each with the unset options left out.
        # An empty section is dropped by `ProviderOptions`.
        #
        # The route keys are spelled here as upstream spells them in its serde
        # renames (`"openai.chat"`, `"openai.responses"`), and the wires state the
        # same two names on their descriptor: a mismatch between the two would drop
        # a typed option silently, which is why
        # `spec/crig/providers/openai/extension_spec.cr` asserts they agree.
        def sections : Hash(String, JSON::Any)
          {
            Crig::Completion::Options::ProviderOptions::SHARED => @shared.to_json_value,
            "openai.chat"                                      => @chat.to_json_value,
            "openai.responses"                                 => @responses.to_json_value,
          }
        end
      end

      # The fields both OpenAI routes take at the top level of the body.
      struct OpenAiShared
        # `store`: whether the provider keeps the response. On Responses, `false`
        # also sends prior reasoning with its ciphertext instead of by reference.
        getter store : Bool?
        # `metadata`: string pairs the provider keeps with the response.
        getter metadata : Hash(String, String)
        # `prompt_cache_key`: the key the provider routes cached prompts by.
        getter prompt_cache_key : String?
        # `safety_identifier`: a stable, hashed id of the end user.
        getter safety_identifier : String?

        def initialize(
          @store : Bool? = nil,
          @metadata : Hash(String, String) = Hash(String, String).new,
          @prompt_cache_key : String? = nil,
          @safety_identifier : String? = nil,
        )
        end

        # Send `store`.
        def store(store : Bool) : self
          self.class.new(store, @metadata, @prompt_cache_key, @safety_identifier)
        end

        # Add `key: value` to `metadata`.
        def metadata(key : String, value : String) : self
          self.class.new(@store, @metadata.merge({key => value}), @prompt_cache_key, @safety_identifier)
        end

        # Send `prompt_cache_key`.
        def prompt_cache_key(key : String) : self
          self.class.new(@store, @metadata, key, @safety_identifier)
        end

        # Send `safety_identifier`.
        def safety_identifier(id : String) : self
          self.class.new(@store, @metadata, @prompt_cache_key, id)
        end

        # The object the body carries, with the unset fields left out.
        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              # `false` is a set option ("do not keep the response"), so it is
              # written; only an unset one is left out.
              if keeps = @store
                json.field "store", keeps
              elsif @store == false
                json.field "store", false
              end
              unless @metadata.empty?
                json.field "metadata" do
                  json.object do
                    @metadata.keys.sort!.each { |key| json.field key, @metadata[key] }
                  end
                end
              end
              if value = @prompt_cache_key
                json.field "prompt_cache_key", value
              end
              if value = @safety_identifier
                json.field "safety_identifier", value
              end
            end
          end
        end

        # Whether the section writes no field.
        def empty? : Bool
          @store.nil? && @metadata.empty? && @prompt_cache_key.nil? && @safety_identifier.nil?
        end
      end

      # The typed view of an OpenAI reply (upstream `OpenAiExtras`). A field the
      # reply does not carry, including one only the other route returns, is nil.
      struct OpenAiExtras
        include Crig::Completion::Options::ReplyExtras

        # `/service_tier`: the tier that served the request, on both routes.
        getter service_tier : String?
        # `/reasoning/effort` on Responses: the effort the model used.
        getter reasoning_effort : String?
        # `/reasoning/summary` on Responses: `auto`, `concise` or `detailed`.
        getter reasoning_summary : String?
        # `/reasoning/mode` on Responses: `standard` or `pro`.
        getter reasoning_mode : String?
        # `/reasoning/context` on Responses: `auto`, `all_turns` or
        # `current_turn`.
        getter reasoning_context : String?
        # `/prompt_cache_retention` on Responses: `in_memory` or `24h`.
        getter prompt_cache_retention : String?
        # `/incomplete_details/reason` on Responses, such as `max_output_tokens`.
        getter incomplete_reason : String?
        # The `phase` of each `message` item in `/output` on Responses, in order;
        # nil when the output holds no message.
        getter phases : Array(ItemPhase)?
        # `/billing/payer` on a unary Responses reply: who pays for it.
        getter billing_payer : String?
        # `/system_fingerprint` on Chat: the backend configuration's fingerprint.
        getter system_fingerprint : String?
        # `/usage/prompt_tokens_details` on Chat.
        getter prompt_tokens_details : PromptTokensDetails?
        # `/usage/completion_tokens_details` on Chat.
        getter completion_tokens_details : CompletionTokensDetails?
        # `/choices/0/message/annotations` on Chat, such as URL citations.
        getter annotations : Array(JSON::Any)?

        def initialize(
          @service_tier : String? = nil,
          @reasoning_effort : String? = nil,
          @reasoning_summary : String? = nil,
          @reasoning_mode : String? = nil,
          @reasoning_context : String? = nil,
          @prompt_cache_retention : String? = nil,
          @incomplete_reason : String? = nil,
          @phases : Array(ItemPhase)? = nil,
          @billing_payer : String? = nil,
          @system_fingerprint : String? = nil,
          @prompt_tokens_details : PromptTokensDetails? = nil,
          @completion_tokens_details : CompletionTokensDetails? = nil,
          @annotations : Array(JSON::Any)? = nil,
        )
        end

        # The chat half of a reply's fields. The route is read, because the two
        # halves sit in different places.
        def self.from_reply(api : String, raw : JSON::Any) : self
          fields = Crig::Completion::Options
          if api == "openai.chat"
            return new(
              service_tier: fields.reply_text(raw, "/service_tier"),
              system_fingerprint: fields.reply_text(raw, "/system_fingerprint"),
              prompt_tokens_details: fields.reply_typed(raw, "/usage/prompt_tokens_details", PromptTokensDetails),
              completion_tokens_details: fields.reply_typed(raw, "/usage/completion_tokens_details", CompletionTokensDetails),
              annotations: fields.reply_array(raw, "/choices/0/message/annotations"),
            )
          end
          envelope = Envelope.from_reply(raw)
          new(
            service_tier: envelope.service_tier,
            reasoning_effort: envelope.reasoning_effort,
            reasoning_summary: envelope.reasoning_summary,
            reasoning_mode: envelope.reasoning_mode,
            reasoning_context: envelope.reasoning_context,
            prompt_cache_retention: envelope.prompt_cache_retention,
            incomplete_reason: envelope.incomplete_reason,
            phases: envelope.phases,
            billing_payer: fields.reply_text(raw, "/billing/payer"),
          )
        end
      end
    end
  end
end
