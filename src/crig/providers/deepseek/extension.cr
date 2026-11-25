require "json"
require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../deepseek"

module Crig
  module Providers
    module DeepSeek
      # DeepSeek's typed reply extras (upstream `providers/deepseek/extension.rs`,
      # v0.44 #2750). It lives in its own `extension` module because that is the
      # only place a typed view may live
      # (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      #
      # DeepSeek has no typed request option: thinking and its effort are
      # generation options, so the options write nothing and a reply's extras are
      # the cache counters and the backend fingerprint.
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name DeepSeek's wire reports.
        PROVIDER = Crig::Providers::DeepSeek::PROVIDER_NAME
        # The request options: none.
        alias Options = DeepSeekOptions
        # The typed view of a reply.
        alias Extras = DeepSeekExtras
      end

      # DeepSeek's request options: none beyond the generation options. The type
      # exists so the extension states the same three names as every other
      # provider's.
      struct DeepSeekOptions
        include Crig::Completion::Options::ExtensionOptions

        # The key the request would store these options under.
        def provider : String
          Extension::PROVIDER
        end

        # No section: nothing is written, so the request carries no entry.
        def sections : Hash(String, JSON::Any)
          Hash(String, JSON::Any).new
        end
      end

      # DeepSeek's reply fields. Each is nil when the reply lacks it.
      struct DeepSeekExtras
        include Crig::Completion::Options::ReplyExtras

        # Prompt tokens read from the context cache.
        getter prompt_cache_hit_tokens : Int64?
        # Prompt tokens not in the context cache.
        getter prompt_cache_miss_tokens : Int64?
        # Completion tokens spent reasoning.
        getter reasoning_tokens : Int64?
        # The backend configuration's fingerprint.
        getter system_fingerprint : String?

        def initialize(
          @prompt_cache_hit_tokens : Int64? = nil,
          @prompt_cache_miss_tokens : Int64? = nil,
          @reasoning_tokens : Int64? = nil,
          @system_fingerprint : String? = nil,
        )
        end

        # Read the view from `raw`, the reply's document. The API is not read:
        # DeepSeek's fields sit in the same places on every route it serves.
        def self.from_reply(api : String, raw : JSON::Any) : self
          fields = Crig::Completion::Options
          new(
            prompt_cache_hit_tokens: fields.reply_number(raw, "/usage/prompt_cache_hit_tokens").try(&.to_i64),
            prompt_cache_miss_tokens: fields.reply_number(raw, "/usage/prompt_cache_miss_tokens").try(&.to_i64),
            reasoning_tokens: fields.reply_number(raw, "/usage/completion_tokens_details/reasoning_tokens").try(&.to_i64),
            system_fingerprint: fields.reply_text(raw, "/system_fingerprint"),
          )
        end
      end
    end
  end
end
