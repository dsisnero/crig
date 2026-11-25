require "json"
require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../copilot"

module Crig
  module Providers
    module Copilot
      # GitHub Copilot's typed reply extras (upstream
      # `providers/copilot/extension.rs`, v0.44 #2750). It lives in its own
      # `extension` module because that is the only place a typed view may live
      # (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      #
      # Copilot has no typed request option — its intent is a header, which the
      # wire sets — so the options write nothing, and a reply's extras are what
      # the request was billed plus the content filter's verdicts, on Chat
      # Completions and Responses alike.
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name Copilot's wires report.
        PROVIDER = Crig::Providers::OpenAI::Wire::Dialects::COPILOT.name
        # The request options: none.
        alias Options = CopilotOptions
        # The typed view of a reply.
        alias Extras = CopilotExtras
      end

      # Copilot's request options: none. The type exists so the extension states
      # the same three names as every other provider's.
      struct CopilotOptions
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

      # Copilot's reply fields. Each is nil when the reply lacks it.
      struct CopilotExtras
        include Crig::Completion::Options::ReplyExtras

        # What the request was billed. Both routes.
        getter copilot_usage : CopilotUsage?
        # The content filter's verdicts on the prompt. Chat only.
        getter prompt_filter_results : Array(JSON::Any)?

        def initialize(
          @copilot_usage : CopilotUsage? = nil,
          @prompt_filter_results : Array(JSON::Any)? = nil,
        )
        end

        # Read the view from `raw`, the reply's document. The API is not read:
        # both of Copilot's routes carry the same billing object.
        def self.from_reply(api : String, raw : JSON::Any) : self
          fields = Crig::Completion::Options
          new(
            copilot_usage: fields.reply_typed(raw, "/copilot_usage", CopilotUsage),
            prompt_filter_results: fields.reply_array(raw, "/prompt_filter_results"),
          )
        end
      end

      # What a Copilot request was billed.
      struct CopilotUsage
        include JSON::Serializable

        # The tokens billed, by kind.
        getter token_details : Array(TokenDetail)? = nil
        # The total, in billionths of an AI unit.
        getter total_nano_aiu : Int64? = nil

        def initialize(@token_details : Array(TokenDetail)? = nil, @total_nano_aiu : Int64? = nil)
        end
      end

      # The tokens of one kind a request was billed.
      struct TokenDetail
        include JSON::Serializable

        # The kind, such as `input`, `output` or `cache_read`.
        getter token_type : String? = nil
        # How many tokens.
        getter token_count : Int64? = nil
        # The tokens one price applies to.
        getter batch_size : Int64? = nil
        # The price per batch, in billionths of an AI unit.
        getter cost_per_batch : Int64? = nil

        def initialize(
          @token_type : String? = nil,
          @token_count : Int64? = nil,
          @batch_size : Int64? = nil,
          @cost_per_batch : Int64? = nil,
        )
        end
      end
    end
  end
end
