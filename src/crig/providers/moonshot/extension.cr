require "json"
require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../anthropic/extension"
require "../moonshot"

module Crig
  module Providers
    module Moonshot
      # Moonshot's typed request options and reply extras (upstream
      # `providers/moonshot/extension.rs`, v0.44 #2750). It lives in its own
      # `extension` module because that is the only place a typed view may live
      # (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      #
      # One entry serves both of its APIs: the options are keyed by
      # `"openai.chat"`, which is the OpenAI-format route's API, so its
      # Anthropic-format Messages route reads none of them — that route takes no
      # Moonshot field of its own. The extras read either route's reply.
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name both of Moonshot's wires report.
        PROVIDER = Crig::Providers::Moonshot::PROVIDER_NAME
        # The request options.
        alias Options = MoonshotOptions
        # The typed view of a reply.
        alias Extras = MoonshotExtras
      end

      # Moonshot's request options, by route. The field setters here write the
      # same field as `#chat`, which replaces every field set before it; the
      # Messages API takes none of them.
      struct MoonshotOptions
        include Crig::Completion::Options::ExtensionOptions

        # Sent on the OpenAI-format API only.
        getter chat : MoonshotChat

        def initialize(@chat : MoonshotChat = MoonshotChat.new)
        end

        # The key the request stores these options under.
        def provider : String
          Extension::PROVIDER
        end

        # The OpenAI-format route's section, which is the only one that reads it.
        def sections : Hash(String, JSON::Any)
          {"openai.chat" => @chat.to_json_value}
        end

        # Send `chat`, replacing every field set before it.
        def chat(chat : MoonshotChat) : self
          self.class.new(chat)
        end

        # Keep `keep` earlier turns' thinking in context, as
        # `MoonshotChat#thinking_keep`.
        def thinking_keep(keep : ThinkingKeep) : self
          self.class.new(@chat.thinking_keep(keep))
        end

        # Route the prompt cache by `key`, as `MoonshotChat#prompt_cache_key`.
        def prompt_cache_key(key : String) : self
          self.class.new(@chat.prompt_cache_key(key))
        end
      end

      # The fields Moonshot's OpenAI-format API takes.
      struct MoonshotChat
        # Thinking fields sent beside the mapped thinking type.
        getter thinking : MoonshotThinking
        # Routes requests that share a prefix to the same cache.
        getter prompt_cache_key : String?

        def initialize(
          @thinking : MoonshotThinking = MoonshotThinking.new,
          @prompt_cache_key : String? = nil,
        )
        end

        # Keep `keep` earlier turns' thinking in context.
        def thinking_keep(keep : ThinkingKeep) : self
          self.class.new(@thinking.keep(keep), @prompt_cache_key)
        end

        # Route the prompt cache by `key`.
        def prompt_cache_key(key : String) : self
          self.class.new(@thinking, key)
        end

        # The object the section carries, with the unset fields left out.
        def to_json_value : JSON::Any
          fields = {} of String => JSON::Any
          fields["thinking"] = @thinking.to_json_value unless @thinking.empty?
          if key = @prompt_cache_key
            fields["prompt_cache_key"] = JSON::Any.new(key)
          end
          JSON::Any.new(fields)
        end
      end

      # The `thinking` fields Moonshot takes beside the type the generation
      # options map.
      struct MoonshotThinking
        # Which earlier turns' thinking the model keeps in context.
        getter keep : ThinkingKeep?

        def initialize(@keep : ThinkingKeep? = nil)
        end

        def keep(keep : ThinkingKeep) : self
          self.class.new(keep)
        end

        # Whether no field is set, which writes nothing.
        def empty? : Bool
          @keep.nil?
        end

        def to_json_value : JSON::Any
          fields = {} of String => JSON::Any
          if value = @keep
            fields["keep"] = JSON::Any.new(value.to_wire)
          end
          JSON::Any.new(fields)
        end
      end

      # Which earlier turns' thinking the model keeps in context.
      enum ThinkingKeep
        # Every turn's.
        All

        # The lower-case word the API reads.
        def to_wire : String
          case self
          in .all? then "all"
          end
        end
      end

      # Moonshot's reply fields. Each is nil when the reply lacks it.
      struct MoonshotExtras
        include Crig::Completion::Options::ReplyExtras

        # The first choice's own usage. OpenAI-format API only.
        getter choice_usage : JSON::Any?
        # Prompt token details. OpenAI-format API only.
        getter prompt_tokens_details : JSON::Any?
        # `stop_reason`, verbatim. Messages route.
        getter stop_reason : String?
        # `stop_sequence`: the stop sequence the turn ended on. Messages route.
        getter stop_sequence : String?

        def initialize(
          @choice_usage : JSON::Any? = nil,
          @prompt_tokens_details : JSON::Any? = nil,
          @stop_reason : String? = nil,
          @stop_sequence : String? = nil,
        )
        end

        # Read the view from `raw`, the reply's document on `api`. The Messages
        # route reads its stop fields through the reader the Anthropic family
        # shares, which refuses another route's document; the OpenAI-format route
        # reads its usage fields; any other API reads an empty view rather than
        # failing, as upstream's does.
        def self.from_reply(api : String, raw : JSON::Any) : self
          if api == "anthropic.messages"
            stop = Crig::Providers::Anthropic::MessagesStop.read("Moonshot", api, raw)
            return new(stop_reason: stop.stop_reason, stop_sequence: stop.stop_sequence)
          end
          return new unless api == "openai.chat"

          fields = Crig::Completion::Options
          new(
            choice_usage: fields.reply_field(raw, "/choices/0/usage"),
            prompt_tokens_details: fields.reply_field(raw, "/usage/prompt_tokens_details"),
          )
        end
      end
    end
  end
end
