require "json"
require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../openai/extension"
require "../chatgpt"

module Crig
  module Providers
    module ChatGPT
      # ChatGPT's typed request options and reply extras (upstream
      # `providers/chatgpt/extension.rs`, v0.44 #2750). It lives in its own
      # `extension` module because that is the only place a typed view may live
      # (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      #
      # The backend speaks only the Responses format, so its options are one
      # `"openai.responses"` section — the API the wire already states — and an
      # `openai` entry is not read here. The reply's extras are the terminal
      # response object's own fields, which the OpenAI extension's `Envelope`
      # reads: one view, shared by both providers, as upstream shares its
      # `pub(crate)` `Envelope`.
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name ChatGPT's wire reports.
        PROVIDER = Crig::Providers::ChatGPT::PROVIDER_NAME
        # The request options.
        alias Options = ChatGptOptions
        # The typed view of a reply.
        alias Extras = ChatGptExtras
      end

      # ChatGPT's request options. An unset field is not sent. The backend stores
      # nothing, so there is no `store`: the wire always sends `false`.
      struct ChatGptOptions
        include Crig::Completion::Options::ExtensionOptions

        # The Responses fields, the only route the backend takes.
        getter responses : ChatGptResponses

        def initialize(@responses : ChatGptResponses = ChatGptResponses.new)
        end

        # The key the request stores these options under.
        def provider : String
          Extension::PROVIDER
        end

        # The one section, keyed by the API its wire states.
        def sections : Hash(String, JSON::Any)
          {"openai.responses" => @responses.to_json_value}
        end

        # Send `prompt_cache_key`, the key the backend routes cached prompts by.
        def prompt_cache_key(key : String) : self
          self.class.new(@responses.prompt_cache_key(key))
        end

        # Add `key` = `value` to `client_metadata`, string pairs describing the
        # client.
        def client_metadata(key : String, value : String) : self
          self.class.new(@responses.client_metadata(key, value))
        end

        # Send `access_programs`: the access programs the request runs under.
        def access_programs(programs : Crig::Providers::OpenAI::AccessPrograms) : self
          self.class.new(@responses.access_programs(programs))
        end
      end

      # The fields the ChatGPT backend takes at the top level of a Responses
      # body.
      struct ChatGptResponses
        # `prompt_cache_key`: the key the backend routes cached prompts by. A
        # stable one, such as a conversation id, keeps a conversation's cache.
        getter prompt_cache_key : String?
        # `client_metadata`: string pairs describing the client.
        getter client_metadata : Hash(String, String)
        # `access_programs`: the access programs the request runs under.
        getter access_programs : Crig::Providers::OpenAI::AccessPrograms?

        def initialize(
          @prompt_cache_key : String? = nil,
          @client_metadata : Hash(String, String) = Hash(String, String).new,
          @access_programs : Crig::Providers::OpenAI::AccessPrograms? = nil,
        )
        end

        def prompt_cache_key(key : String) : self
          self.class.new(key, @client_metadata, @access_programs)
        end

        def client_metadata(key : String, value : String) : self
          self.class.new(@prompt_cache_key, @client_metadata.merge({key => value}), @access_programs)
        end

        def access_programs(programs : Crig::Providers::OpenAI::AccessPrograms) : self
          self.class.new(@prompt_cache_key, @client_metadata, programs)
        end

        # The object the section carries, with the unset fields left out and the
        # metadata sorted by key, as upstream's `BTreeMap` is.
        def to_json_value : JSON::Any
          fields = {} of String => JSON::Any
          if key = @prompt_cache_key
            fields["prompt_cache_key"] = JSON::Any.new(key)
          end
          unless @client_metadata.empty?
            metadata = {} of String => JSON::Any
            @client_metadata.keys.sort!.each { |name| metadata[name] = JSON::Any.new(@client_metadata[name]) }
            fields["client_metadata"] = JSON::Any.new(metadata)
          end
          if programs = @access_programs
            fields["access_programs"] = programs.to_json_value
          end
          JSON::Any.new(fields)
        end
      end

      # The typed view of a ChatGPT reply: the terminal response object of its
      # event stream. A field the reply does not carry is nil.
      struct ChatGptExtras
        include Crig::Completion::Options::ReplyExtras

        # `/service_tier`: the tier that served the request.
        getter service_tier : String?
        # `/reasoning/effort`: the effort the model used.
        getter reasoning_effort : String?
        # `/reasoning/summary`: `auto`, `concise` or `detailed`.
        getter reasoning_summary : String?
        # `/reasoning/mode`: `standard` or `pro`.
        getter reasoning_mode : String?
        # `/reasoning/context`: `auto`, `all_turns` or `current_turn`.
        getter reasoning_context : String?
        # `/prompt_cache_retention`: the backend keeps prompts for `24h`.
        getter prompt_cache_retention : String?
        # `/incomplete_details/reason`, such as `max_output_tokens`.
        getter incomplete_reason : String?
        # The `phase` of each `message` item in `/output`; nil when the output
        # holds no message.
        getter phases : Array(Crig::Providers::OpenAI::ItemPhase)?

        def initialize(
          @service_tier : String? = nil,
          @reasoning_effort : String? = nil,
          @reasoning_summary : String? = nil,
          @reasoning_mode : String? = nil,
          @reasoning_context : String? = nil,
          @prompt_cache_retention : String? = nil,
          @incomplete_reason : String? = nil,
          @phases : Array(Crig::Providers::OpenAI::ItemPhase)? = nil,
        )
        end

        # Read the view from `raw`, the terminal response object. The API is not
        # read: the backend speaks only the Responses format.
        def self.from_reply(api : String, raw : JSON::Any) : self
          envelope = Crig::Providers::OpenAI::Envelope.from_reply(raw)
          new(
            service_tier: envelope.service_tier,
            reasoning_effort: envelope.reasoning_effort,
            reasoning_summary: envelope.reasoning_summary,
            reasoning_mode: envelope.reasoning_mode,
            reasoning_context: envelope.reasoning_context,
            prompt_cache_retention: envelope.prompt_cache_retention,
            incomplete_reason: envelope.incomplete_reason,
            phases: envelope.phases,
          )
        end
      end
    end
  end
end
