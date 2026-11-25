require "json"
require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../anthropic/extension"
require "../zai"

module Crig
  module Providers
    module ZAI
      # Z.AI's typed request options and reply extras (upstream
      # `providers/zai/extension.rs`, v0.44 #2750). It lives in its own
      # `extension` module because that is the only place a typed view may live
      # (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      #
      # One entry serves its OpenAI-format API and its Anthropic-format Messages
      # API: the section goes to the OpenAI-format route only, because the
      # Messages API takes no Z.AI field of its own. The extras read either
      # route's reply.
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name both of Z.AI's wires report.
        PROVIDER = Crig::Providers::ZAI::PROVIDER_NAME
        # The request options.
        alias Options = ZaiOptions
        # The typed view of a reply.
        alias Extras = ZaiExtras
      end

      # Z.AI's request options, by route. The field setters here write the same
      # field as `chat`, which replaces every field set before it, and the
      # Messages API takes none of them.
      struct ZaiOptions
        include Crig::Completion::Options::ExtensionOptions

        # Sent on the OpenAI-format API only.
        getter chat : ZaiChat

        def initialize(@chat : ZaiChat = ZaiChat.new)
        end

        # The key the request stores these options under.
        def provider : String
          Extension::PROVIDER
        end

        # The route's section, by the API its wire states. An empty one is
        # dropped by `ProviderOptions#set`, so the Messages route sends nothing.
        def sections : Hash(String, JSON::Any)
          {"openai.chat" => @chat.to_json_value}
        end

        # Send `chat` on the OpenAI-format API.
        def chat(chat : ZaiChat) : self
          self.class.new(chat)
        end

        # Whether to sample, on the OpenAI-format API, as `ZaiChat#do_sample`.
        def do_sample(sample : Bool) : self
          self.class.new(@chat.do_sample(sample))
        end

        # Identify the request as `id`, on the OpenAI-format API, as
        # `ZaiChat#request_id`.
        def request_id(id : String) : self
          self.class.new(@chat.request_id(id))
        end

        # Name the end user, on the OpenAI-format API, as `ZaiChat#user_id`.
        def user_id(id : String) : self
          self.class.new(@chat.user_id(id))
        end

        # Whether earlier turns' thinking is dropped from context, on the
        # OpenAI-format API, as `ZaiChat#clear_thinking`.
        def clear_thinking(clear : Bool) : self
          self.class.new(@chat.clear_thinking(clear))
        end
      end

      # The fields Z.AI's OpenAI-format API takes. Each unset field is left out
      # of the body.
      struct ZaiChat
        # Whether to sample; `false` decodes greedily.
        getter do_sample : Bool?
        # The caller's id for the request.
        getter request_id : String?
        # A stable id of the end user.
        getter user_id : String?
        # The thinking fields sent beside the mapped thinking type.
        getter thinking : ZaiThinking

        def initialize(
          @do_sample : Bool? = nil,
          @request_id : String? = nil,
          @user_id : String? = nil,
          @thinking : ZaiThinking = ZaiThinking.new,
        )
        end

        # Whether to sample.
        def do_sample(sample : Bool) : self
          self.class.new(sample, @request_id, @user_id, @thinking)
        end

        # Identify the request as `id`.
        def request_id(id : String) : self
          self.class.new(@do_sample, id, @user_id, @thinking)
        end

        # Name the end user.
        def user_id(id : String) : self
          self.class.new(@do_sample, @request_id, id, @thinking)
        end

        # Whether earlier turns' thinking is dropped from context.
        def clear_thinking(clear : Bool) : self
          self.class.new(@do_sample, @request_id, @user_id, @thinking.clear_thinking(clear))
        end

        # The object the section carries, with the unset fields left out. `false`
        # is a set value, so it is written; an empty `thinking` object is
        # omitted, as upstream's `is_empty` skip does.
        def to_json_value : JSON::Any
          fields = {} of String => JSON::Any
          unless @do_sample.nil?
            fields["do_sample"] = JSON::Any.new(@do_sample)
          end
          if id = @request_id
            fields["request_id"] = JSON::Any.new(id)
          end
          if id = @user_id
            fields["user_id"] = JSON::Any.new(id)
          end
          fields["thinking"] = @thinking.to_json_value unless @thinking.empty?
          JSON::Any.new(fields)
        end
      end

      # The `thinking` fields Z.AI takes beside the type the generation options
      # map.
      struct ZaiThinking
        # Whether earlier turns' thinking is dropped from context.
        getter clear_thinking : Bool?

        def initialize(@clear_thinking : Bool? = nil)
        end

        # Whether earlier turns' thinking is dropped from context.
        def clear_thinking(clear : Bool) : self
          self.class.new(clear)
        end

        # Whether no field is set, which keeps the object out of the body.
        def empty? : Bool
          @clear_thinking.nil?
        end

        # The object the section nests under `thinking`.
        def to_json_value : JSON::Any
          fields = {} of String => JSON::Any
          unless @clear_thinking.nil?
            fields["clear_thinking"] = JSON::Any.new(@clear_thinking)
          end
          JSON::Any.new(fields)
        end
      end

      # Z.AI's reply fields. Each is nil when the reply lacks it.
      struct ZaiExtras
        include Crig::Completion::Options::ReplyExtras

        # The request's id. OpenAI-format API only.
        getter request_id : String?
        # `stop_reason`, verbatim. Messages route.
        getter stop_reason : String?
        # `stop_sequence`: the stop sequence the turn ended on. Messages route.
        getter stop_sequence : String?

        def initialize(
          @request_id : String? = nil,
          @stop_reason : String? = nil,
          @stop_sequence : String? = nil,
        )
        end

        # Read the view from `raw`, the reply's document on `api`. The Messages
        # route reads its stop fields through the reader the Anthropic family
        # shares, which refuses another route's document; the OpenAI-format route
        # reads the request id; any other API reads an empty view rather than
        # failing, as upstream's does.
        def self.from_reply(api : String, raw : JSON::Any) : self
          if api == "anthropic.messages"
            stop = Crig::Providers::Anthropic::MessagesStop.read("Z.AI", api, raw)
            return new(stop_reason: stop.stop_reason, stop_sequence: stop.stop_sequence)
          end
          return new unless api == "openai.chat"

          new(request_id: Crig::Completion::Options.reply_text(raw, "/request_id"))
        end
      end
    end
  end
end
