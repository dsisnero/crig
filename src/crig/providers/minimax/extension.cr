require "json"
require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../anthropic/extension"
require "../minimax"

module Crig
  module Providers
    module MiniMax
      # MiniMax's typed request options and reply extras (upstream
      # `providers/minimax/extension.rs`, v0.44 #2750). It lives in its own
      # `extension` module because that is the only place a typed view may live
      # (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      #
      # One entry serves both of its APIs, each section going only to its route:
      # `"openai.chat"` carries `reasoning_split` and `"anthropic.messages"`
      # carries the end-user id. The extras read either route's reply.
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name both of MiniMax's wires report.
        PROVIDER = Crig::Providers::MiniMax::PROVIDER_NAME
        # The request options.
        alias Options = MiniMaxOptions
        # The typed view of a reply.
        alias Extras = MiniMaxExtras
      end

      # MiniMax's request options, by route. The field setters here write the same
      # field as the section setters, which replace every field of their section
      # set before them, and each names the one route that sends it.
      struct MiniMaxOptions
        include Crig::Completion::Options::ExtensionOptions

        # Sent on the OpenAI-format API only.
        getter chat : MiniMaxChat
        # Sent on the Anthropic-format Messages API only.
        getter messages : MiniMaxMessages

        def initialize(
          @chat : MiniMaxChat = MiniMaxChat.new,
          @messages : MiniMaxMessages = MiniMaxMessages.new,
        )
        end

        # The key the request stores these options under.
        def provider : String
          Extension::PROVIDER
        end

        # Each route's section, by the API its wire states. An empty one is
        # dropped by `ProviderOptions#set`.
        def sections : Hash(String, JSON::Any)
          {
            "openai.chat"        => @chat.to_json_value,
            "anthropic.messages" => @messages.to_json_value,
          }
        end

        # Send `chat` on the OpenAI-format API.
        def chat(chat : MiniMaxChat) : self
          self.class.new(chat, @messages)
        end

        # Send `messages` on the Messages API.
        def messages(messages : MiniMaxMessages) : self
          self.class.new(@chat, messages)
        end

        # Return the reasoning apart from the content when `split`, on the
        # OpenAI-format API only.
        def reasoning_split(split : Bool) : self
          self.class.new(@chat.reasoning_split(split), @messages)
        end

        # Send `user_id` as `metadata.user_id`, on the Messages API only.
        def metadata_user_id(user_id : String) : self
          self.class.new(@chat, @messages.metadata_user_id(user_id))
        end
      end

      # The fields MiniMax's OpenAI-format API takes.
      struct MiniMaxChat
        # Whether the reasoning comes back in `reasoning_details` rather than in
        # `<think>` tags in the content.
        getter reasoning_split : Bool?

        def initialize(@reasoning_split : Bool? = nil)
        end

        # Return the reasoning apart from the content when `split`.
        def reasoning_split(split : Bool) : self
          self.class.new(split)
        end

        # The object the section carries, with the unset field left out. `false`
        # is a set value, so it is written.
        def to_json_value : JSON::Any
          fields = {} of String => JSON::Any
          unless @reasoning_split.nil?
            fields["reasoning_split"] = JSON::Any.new(@reasoning_split)
          end
          JSON::Any.new(fields)
        end
      end

      # The fields MiniMax's Messages API takes. Each unset field is left out of
      # the body.
      struct MiniMaxMessages
        # `metadata.user_id`: an opaque id of the end user.
        getter metadata_user_id : String?

        def initialize(@metadata_user_id : String? = nil)
        end

        # Send `user_id` as `metadata.user_id`.
        def metadata_user_id(user_id : String) : self
          self.class.new(user_id)
        end

        # The object the section carries, with the end-user id nested under
        # `metadata`.
        def to_json_value : JSON::Any
          fields = {} of String => JSON::Any
          if user_id = @metadata_user_id
            fields["metadata"] = JSON::Any.new({"user_id" => JSON::Any.new(user_id)})
          end
          JSON::Any.new(fields)
        end
      end

      # MiniMax's reply fields. Each is nil when the reply lacks it.
      struct MiniMaxExtras
        include Crig::Completion::Options::ReplyExtras

        # The first choice's reasoning, split from the content. OpenAI-format API
        # only.
        getter reasoning_details : Array(JSON::Any)?
        # MiniMax's status envelope. OpenAI-format API only.
        getter base_resp : JSON::Any?
        # `stop_reason`, verbatim. Messages route.
        getter stop_reason : String?
        # `stop_sequence`: the stop sequence the turn ended on. Messages route.
        getter stop_sequence : String?

        def initialize(
          @reasoning_details : Array(JSON::Any)? = nil,
          @base_resp : JSON::Any? = nil,
          @stop_reason : String? = nil,
          @stop_sequence : String? = nil,
        )
        end

        # Read the view from `raw`, the reply's document on `api`. The Messages
        # route reads its stop fields through the reader the Anthropic family
        # shares, which refuses another route's document; the OpenAI-format route
        # reads its reasoning and status envelope; any other API reads an empty
        # view rather than failing, as upstream's does.
        def self.from_reply(api : String, raw : JSON::Any) : self
          if api == "anthropic.messages"
            stop = Crig::Providers::Anthropic::MessagesStop.read("MiniMax", api, raw)
            return new(stop_reason: stop.stop_reason, stop_sequence: stop.stop_sequence)
          end
          return new unless api == "openai.chat"

          fields = Crig::Completion::Options
          new(
            reasoning_details: fields.reply_array(raw, "/choices/0/message/reasoning_details"),
            base_resp: fields.reply_field(raw, "/base_resp"),
          )
        end
      end
    end
  end
end
