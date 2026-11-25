require "json"
require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../xai"

module Crig
  module Providers
    module XAI
      # xAI's typed request options and reply extras (upstream
      # `providers/xai/extension.rs`, v0.44 #2750). It lives in its own
      # `extension` module because that is the only place a typed view may live
      # (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      #
      # One option reaches both routes, so it is in the shared section, and the
      # extras are what the reply's `usage` reports about cost and server-side
      # tools.
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name xAI's wires report.
        PROVIDER = Crig::Providers::OpenAI::Wire::Dialects::XAI.name
        # The request options.
        alias Options = XaiOptions
        # The typed view of a reply.
        alias Extras = XaiExtras
      end

      # xAI's request options.
      struct XaiOptions
        include Crig::Completion::Options::ExtensionOptions

        # The fields both routes take.
        getter shared : XaiShared

        def initialize(@shared : XaiShared = XaiShared.new)
        end

        # The key the request stores these options under.
        def provider : String
          Extension::PROVIDER
        end

        # The shared section, with the unset option left out.
        def sections : Hash(String, JSON::Any)
          {Crig::Completion::Options::ProviderOptions::SHARED => @shared.to_json_value}
        end

        # Route the prompt cache by `key`: requests that share a prefix reach the
        # same cache.
        def prompt_cache_key(key : String) : self
          self.class.new(@shared.prompt_cache_key(key))
        end
      end

      # The fields xAI takes on both routes.
      struct XaiShared
        # Routes requests that share a prefix to the same cache.
        getter prompt_cache_key : String?

        def initialize(@prompt_cache_key : String? = nil)
        end

        def prompt_cache_key(key : String) : self
          self.class.new(key)
        end

        # The object both routes carry, with the unset field left out.
        def to_json_value : JSON::Any
          fields = {} of String => JSON::Any
          if key = @prompt_cache_key
            fields["prompt_cache_key"] = JSON::Any.new(key)
          end
          JSON::Any.new(fields)
        end
      end

      # xAI's reply fields, from `usage` on both routes. Each is nil when the
      # reply lacks it.
      struct XaiExtras
        include Crig::Completion::Options::ReplyExtras

        # The request's cost in ticks of 10^-10 USD.
        getter cost_in_usd_ticks : Int64?
        # Search sources the request read.
        getter num_sources_used : Int64?
        # Server-side tool calls the request made.
        getter num_server_side_tools_used : Int64?
        # Server-side tool calls per tool, such as `web_search_calls`.
        getter server_side_tool_usage_details : Hash(String, JSON::Any)?

        def initialize(
          @cost_in_usd_ticks : Int64? = nil,
          @num_sources_used : Int64? = nil,
          @num_server_side_tools_used : Int64? = nil,
          @server_side_tool_usage_details : Hash(String, JSON::Any)? = nil,
        )
        end

        # Read the view from `raw`, the reply's document. The API is not read:
        # xAI reports the same `usage` fields on both routes.
        def self.from_reply(api : String, raw : JSON::Any) : self
          fields = Crig::Completion::Options
          new(
            cost_in_usd_ticks: fields.reply_number(raw, "/usage/cost_in_usd_ticks").try(&.to_i64),
            num_sources_used: fields.reply_number(raw, "/usage/num_sources_used").try(&.to_i64),
            num_server_side_tools_used: fields.reply_number(raw, "/usage/num_server_side_tools_used").try(&.to_i64),
            server_side_tool_usage_details: fields.reply_object(raw, "/usage/server_side_tool_usage_details"),
          )
        end
      end
    end
  end
end
