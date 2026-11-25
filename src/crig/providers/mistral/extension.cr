require "json"
require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../openai/extension"
require "../mistral"

module Crig
  module Providers
    module Mistral
      # Mistral's typed request options and reply extras (upstream
      # `providers/mistral/extension.rs`, v0.44 #2750). It lives in its own
      # `extension` module because that is the only place a typed view may live
      # (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      #
      # Every option is in the shared section, so one entry serves every route;
      # the reply's extras are the usage counters Mistral adds to the OpenAI
      # shape.
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name Mistral's wires report.
        PROVIDER = Crig::Providers::Mistral::PROVIDER_NAME
        # The request options.
        alias Options = MistralOptions
        # The typed view of a reply.
        alias Extras = MistralExtras
      end

      # The system prompt Mistral adds for a reasoning model.
      enum PromptMode
        # The reasoning system prompt.
        Reasoning

        # The lower-case word Mistral reads.
        def to_wire : String
          case self
          in .reasoning? then "reasoning"
          end
        end
      end

      # Mistral's request options.
      struct MistralOptions
        include Crig::Completion::Options::ExtensionOptions

        # The fields every route takes.
        getter shared : MistralShared

        def initialize(@shared : MistralShared = MistralShared.new)
        end

        # The key the request stores these options under.
        def provider : String
          Extension::PROVIDER
        end

        # The shared section, by the API a wire states. An empty one is dropped
        # by `ProviderOptions#set`, so a request that sets nothing carries no
        # entry.
        def sections : Hash(String, JSON::Any)
          {Crig::Completion::Options::ProviderOptions::SHARED => @shared.to_json_value}
        end

        # Add Mistral's `mode` system prompt.
        def prompt_mode(mode : PromptMode) : self
          self.class.new(@shared.prompt_mode(mode))
        end

        # Whether Mistral prepends its safety prompt.
        def safe_prompt(safe : Bool) : self
          self.class.new(@shared.safe_prompt(safe))
        end

        # Route the prompt cache by `key`.
        def prompt_cache_key(key : String) : self
          self.class.new(@shared.prompt_cache_key(key))
        end

        # Penalize tokens by how often they already appear.
        def frequency_penalty(penalty : Float64) : self
          self.class.new(@shared.frequency_penalty(penalty))
        end

        # Penalize tokens that already appear.
        def presence_penalty(penalty : Float64) : self
          self.class.new(@shared.presence_penalty(penalty))
        end

        # Predict the output as `content`.
        def prediction(content : String) : self
          self.class.new(@shared.prediction(content))
        end
      end

      # The fields Mistral takes. Each unset field is left out of the body.
      struct MistralShared
        # The system prompt Mistral adds for a reasoning model.
        getter prompt_mode : PromptMode?
        # Whether Mistral prepends its safety prompt.
        getter safe_prompt : Bool?
        # The prompt-cache routing key.
        getter prompt_cache_key : String?
        # Penalizes tokens by how often they already appear.
        getter frequency_penalty : Float64?
        # Penalizes tokens that already appear.
        getter presence_penalty : Float64?
        # Predicted output, in OpenAI's shape (`{"type": "content", …}`).
        getter prediction : Crig::Providers::OpenAI::Prediction?

        def initialize(
          @prompt_mode : PromptMode? = nil,
          @safe_prompt : Bool? = nil,
          @prompt_cache_key : String? = nil,
          @frequency_penalty : Float64? = nil,
          @presence_penalty : Float64? = nil,
          @prediction : Crig::Providers::OpenAI::Prediction? = nil,
        )
        end

        # Add Mistral's `mode` system prompt.
        def prompt_mode(mode : PromptMode) : self
          self.class.new(mode, @safe_prompt, @prompt_cache_key, @frequency_penalty, @presence_penalty, @prediction)
        end

        # Whether Mistral prepends its safety prompt.
        def safe_prompt(safe : Bool) : self
          self.class.new(@prompt_mode, safe, @prompt_cache_key, @frequency_penalty, @presence_penalty, @prediction)
        end

        # Route the prompt cache by `key`.
        def prompt_cache_key(key : String) : self
          self.class.new(@prompt_mode, @safe_prompt, key, @frequency_penalty, @presence_penalty, @prediction)
        end

        # Penalize tokens by how often they already appear.
        def frequency_penalty(penalty : Float64) : self
          self.class.new(@prompt_mode, @safe_prompt, @prompt_cache_key, penalty, @presence_penalty, @prediction)
        end

        # Penalize tokens that already appear.
        def presence_penalty(penalty : Float64) : self
          self.class.new(@prompt_mode, @safe_prompt, @prompt_cache_key, @frequency_penalty, penalty, @prediction)
        end

        # Predict the output as `content`.
        def prediction(content : String) : self
          self.class.new(
            @prompt_mode,
            @safe_prompt,
            @prompt_cache_key,
            @frequency_penalty,
            @presence_penalty,
            Crig::Providers::OpenAI::Prediction.content(content),
          )
        end

        # The object the section carries, with the unset fields left out.
        # `false` is a set value, so it is written.
        def to_json_value : JSON::Any
          fields = {} of String => JSON::Any
          if mode = @prompt_mode
            fields["prompt_mode"] = JSON::Any.new(mode.to_wire)
          end
          unless @safe_prompt.nil?
            fields["safe_prompt"] = JSON::Any.new(@safe_prompt)
          end
          if key = @prompt_cache_key
            fields["prompt_cache_key"] = JSON::Any.new(key)
          end
          unless @frequency_penalty.nil?
            fields["frequency_penalty"] = JSON::Any.new(@frequency_penalty)
          end
          unless @presence_penalty.nil?
            fields["presence_penalty"] = JSON::Any.new(@presence_penalty)
          end
          if prediction = @prediction
            fields["prediction"] = prediction.to_json_value
          end
          JSON::Any.new(fields)
        end
      end

      # Mistral's reply fields. Each is nil when the reply lacks it.
      struct MistralExtras
        include Crig::Completion::Options::ReplyExtras

        # The service tier that served the request.
        getter service_tier : String?
        # Seconds of audio in the prompt.
        getter prompt_audio_seconds : Int64?
        # Prompt tokens read from the cache, as older replies report them.
        getter num_cached_tokens : Int64?
        # Prompt token details.
        getter prompt_tokens_details : MistralPromptTokens?

        def initialize(
          @service_tier : String? = nil,
          @prompt_audio_seconds : Int64? = nil,
          @num_cached_tokens : Int64? = nil,
          @prompt_tokens_details : MistralPromptTokens? = nil,
        )
        end

        # Read the view from `raw`, the reply's document. Mistral adds its
        # counters to the shared `usage` object, so the read states no route and
        # reads an empty view — not an error — from a reply that lacks them.
        def self.from_reply(_api : String, raw : JSON::Any) : self
          fields = Crig::Completion::Options
          new(
            service_tier: fields.reply_text(raw, "/usage/service_tier"),
            prompt_audio_seconds: fields.reply_number(raw, "/usage/prompt_audio_seconds").try(&.to_i64),
            num_cached_tokens: fields.reply_number(raw, "/usage/num_cached_tokens").try(&.to_i64),
            prompt_tokens_details: fields.reply_typed(raw, "/usage/prompt_tokens_details", MistralPromptTokens),
          )
        end
      end

      # Where a Mistral reply's prompt tokens went.
      struct MistralPromptTokens
        include JSON::Serializable

        # Tokens read from the cache.
        getter cached_tokens : Int64? = nil
        # Audio tokens.
        getter audio_tokens : Int64? = nil

        def initialize(@cached_tokens : Int64? = nil, @audio_tokens : Int64? = nil)
        end
      end
    end
  end
end
