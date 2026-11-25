require "json"
require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../perplexity"

module Crig
  module Providers
    module Perplexity
      # Perplexity's typed reply extras (upstream
      # `providers/perplexity/extension.rs`, v0.44 #2750). It lives in its own
      # `extension` module because that is the only place a typed view may live
      # (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      #
      # Perplexity has no typed request option — its Sonar Chat API was retired on
      # 2026-09-27, so its request fields are left to `additional_params` — and a
      # reply's extras are what the search returned: its citations, the results it
      # drew on, the suggested follow-ups and what the request cost.
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name Perplexity's wire reports.
        PROVIDER = Crig::Providers::Perplexity::PROVIDER_NAME
        # The request options: none.
        alias Options = PerplexityOptions
        # The typed view of a reply.
        alias Extras = PerplexityExtras
      end

      # Perplexity's request options: none. The type exists so the extension
      # states the same three names as every other provider's.
      struct PerplexityOptions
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

      # Perplexity's reply fields. Each is nil when the reply lacks it.
      struct PerplexityExtras
        include Crig::Completion::Options::ReplyExtras

        # The URLs the answer cites, in citation order.
        getter citations : Array(String)?
        # The search results the answer drew on.
        getter search_results : Array(SearchResult)?
        # The images the search returned.
        getter images : Array(JSON::Any)?
        # Follow-up questions Perplexity suggests.
        getter related_questions : Array(String)?
        # What the request cost.
        getter cost : PerplexityCost?
        # How much search context went into the prompt.
        getter search_context_size : String?

        def initialize(
          @citations : Array(String)? = nil,
          @search_results : Array(SearchResult)? = nil,
          @images : Array(JSON::Any)? = nil,
          @related_questions : Array(String)? = nil,
          @cost : PerplexityCost? = nil,
          @search_context_size : String? = nil,
        )
        end

        # Read the view from `raw`, the reply's document. The API is not read:
        # Perplexity's fields are the same wherever rig meets its replies.
        def self.from_reply(api : String, raw : JSON::Any) : self
          fields = Crig::Completion::Options
          new(
            citations: fields.reply_typed(raw, "/citations", Array(String)),
            search_results: fields.reply_typed(raw, "/search_results", Array(SearchResult)),
            images: fields.reply_array(raw, "/images"),
            related_questions: fields.reply_typed(raw, "/related_questions", Array(String)),
            cost: fields.reply_typed(raw, "/usage/cost", PerplexityCost),
            search_context_size: fields.reply_text(raw, "/usage/search_context_size"),
          )
        end
      end

      # One search result the answer drew on.
      struct SearchResult
        include JSON::Serializable

        # The page title.
        getter title : String? = nil
        # The page URL.
        getter url : String? = nil
        # The publication date.
        getter date : String? = nil
        # When the page last changed.
        getter last_updated : String? = nil
        # The excerpt the answer drew on.
        getter snippet : String? = nil
        # Where the result came from, such as `web`.
        getter source : String? = nil

        def initialize(
          @title : String? = nil,
          @url : String? = nil,
          @date : String? = nil,
          @last_updated : String? = nil,
          @snippet : String? = nil,
          @source : String? = nil,
        )
        end
      end

      # What a Perplexity request cost, in USD.
      struct PerplexityCost
        include JSON::Serializable

        # For the prompt tokens.
        getter input_tokens_cost : Float64? = nil
        # For the completion tokens.
        getter output_tokens_cost : Float64? = nil
        # Per request.
        getter request_cost : Float64? = nil
        # In all.
        getter total_cost : Float64? = nil

        def initialize(
          @input_tokens_cost : Float64? = nil,
          @output_tokens_cost : Float64? = nil,
          @request_cost : Float64? = nil,
          @total_cost : Float64? = nil,
        )
        end
      end
    end
  end
end
