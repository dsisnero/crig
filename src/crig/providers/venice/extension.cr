require "json"
require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../venice"

module Crig
  module Providers
    module Venice
      # Venice's typed request options and reply extras (upstream
      # `providers/venice/extension.rs`, v0.44 #2750). It lives in its own
      # `extension` module because that is the only place a typed view may live
      # (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      #
      # Every option is in the shared section, so one entry serves every route.
      # Turning reasoning off is a generation option (`Reasoning::Off`), not a
      # Venice parameter, so the options write none of it.
      #
      # The family's v0.43 vocabulary is **reused, not restated**: `WebSearchMode`,
      # `VeniceParameters` (whose nine upstream fields are all here),
      # `VeniceParametersEcho`, `WebSearchCitation` and `Cost` already carry these
      # shapes, and the extras read the last three through their own
      # `from_json_value`. Two differences from upstream's extension module are
      # recorded rather than changed: the echo groups its fields under
      # `parameters` where upstream's is flat, and `Cost`'s counters default to
      # zero where upstream's are optional.
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name Venice's wire reports.
        PROVIDER = Crig::Providers::Venice::PROVIDER_NAME
        # The request options.
        alias Options = VeniceOptions
        # The typed view of a reply.
        alias Extras = VeniceExtras
      end

      # Venice's request options. The parameter setters here write the same
      # `venice_parameters` entry as `#venice_parameters`, which replaces every
      # entry set before it.
      struct VeniceOptions
        include Crig::Completion::Options::ExtensionOptions

        # The fields every route takes.
        getter shared : VeniceShared

        def initialize(@shared : VeniceShared = VeniceShared.new)
        end

        # The key the request stores these options under.
        def provider : String
          Extension::PROVIDER
        end

        # The shared section, by the API a wire states. An empty one is dropped by
        # `ProviderOptions#set`, so a request that sets nothing carries no entry.
        def sections : Hash(String, JSON::Any)
          {Crig::Completion::Options::ProviderOptions::SHARED => @shared.to_json_value}
        end

        # Send Venice's parameter block `parameters`.
        def venice_parameters(parameters : VeniceParameters) : self
          self.class.new(@shared.venice_parameters(parameters))
        end

        # Route the prompt cache by `key`.
        def prompt_cache_key(key : String) : self
          self.class.new(@shared.prompt_cache_key(key))
        end

        # Converse with the public character `slug`, as
        # `VeniceParameters#character_slug`.
        def character_slug(slug : String) : self
          with_parameters(&.character_slug(slug))
        end

        # Strip `<think>` blocks from the reply, as
        # `VeniceParameters#strip_thinking_response`.
        def strip_thinking_response(strip : Bool) : self
          with_parameters(&.strip_thinking_response(strip))
        end

        # Set the web-search mode, as `VeniceParameters#enable_web_search`.
        def enable_web_search(mode : WebSearchMode) : self
          with_parameters(&.enable_web_search(mode))
        end

        # Cite sources as `[REF]` markers, as
        # `VeniceParameters#enable_web_citations`.
        def enable_web_citations(enable : Bool) : self
          with_parameters(&.enable_web_citations(enable))
        end

        # Include Venice's default system prompt, as
        # `VeniceParameters#include_venice_system_prompt`.
        def include_venice_system_prompt(include_system_prompt : Bool) : self
          with_parameters(&.include_venice_system_prompt(include_system_prompt))
        end

        # Apply `set` to the parameter block, starting from an empty one.
        private def with_parameters(& : VeniceParameters -> VeniceParameters) : self
          venice_parameters(yield(@shared.venice_parameters || VeniceParameters.new))
        end
      end

      # The fields Venice takes. Each unset field is left out of the body.
      struct VeniceShared
        # Venice's own parameter block.
        getter venice_parameters : VeniceParameters?
        # The prompt-cache routing key.
        getter prompt_cache_key : String?

        def initialize(@venice_parameters : VeniceParameters? = nil, @prompt_cache_key : String? = nil)
        end

        # Send Venice's parameter block `parameters`.
        def venice_parameters(parameters : VeniceParameters) : self
          self.class.new(parameters, @prompt_cache_key)
        end

        # Route the prompt cache by `key`.
        def prompt_cache_key(key : String) : self
          self.class.new(@venice_parameters, key)
        end

        # The object the section carries: Venice's block nested under
        # `venice_parameters`, the cache key at the top level.
        def to_json_value : JSON::Any
          fields = {} of String => JSON::Any
          if parameters = @venice_parameters
            fields["venice_parameters"] = parameters.to_json_value
          end
          if key = @prompt_cache_key
            fields["prompt_cache_key"] = JSON::Any.new(key)
          end
          JSON::Any.new(fields)
        end
      end

      # Venice's reply fields. Each is nil when the reply lacks it.
      struct VeniceExtras
        include Crig::Completion::Options::ReplyExtras

        # The parameters Venice applied, echoed.
        getter venice_parameters : VeniceParametersEcho?
        # What the request cost.
        getter cost : Cost?

        def initialize(@venice_parameters : VeniceParametersEcho? = nil, @cost : Cost? = nil)
        end

        # Read the view from `raw`, the reply's document. Both fields sit beside
        # the OpenAI-shaped answer, so the read states no API and reads an empty
        # view — not an error — from a reply that lacks them.
        def self.from_reply(_api : String, raw : JSON::Any) : self
          fields = Crig::Completion::Options
          new(
            venice_parameters: fields.reply_field(raw, "/venice_parameters").try do |value|
              VeniceParametersEcho.from_json_value(value)
            end,
            cost: fields.reply_field(raw, "/cost").try { |value| Cost.from_json_value(value) },
          )
        end
      end
    end
  end
end
