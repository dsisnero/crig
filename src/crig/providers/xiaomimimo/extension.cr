require "json"
require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../anthropic/extension"
require "../xiaomimimo"

module Crig
  module Providers
    module XiaomiMimo
      # Xiaomi MiMo's typed reply extras on its OpenAI-format and Messages APIs
      # (upstream `providers/xiaomimimo/extension.rs`, v0.44 #2750). It lives in
      # its own `extension` module because that is the only place a typed view may
      # live (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      #
      # MiMo has no typed request option: its web search is a server tool the
      # caller declares in `additional_params.tools`, so the options write
      # nothing. A reply on either route reads the fields rig does not
      # normalize — annotations on the OpenAI-format route, the stop fields on
      # the Messages one.
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name both of MiMo's wires report.
        PROVIDER = Crig::Providers::XiaomiMimo::PROVIDER_NAME
        # The request options: none.
        alias Options = XiaomiMimoOptions
        # The typed view of a reply.
        alias Extras = XiaomiMimoExtras
      end

      # Xiaomi MiMo's request options: none, because it has no typed request
      # option. The type exists so the extension states the same three names as
      # every other provider's.
      struct XiaomiMimoOptions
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

      # Xiaomi MiMo's reply fields. Each is nil when the reply lacks it, and each
      # belongs to the route its wire speaks.
      struct XiaomiMimoExtras
        include Crig::Completion::Options::ReplyExtras

        # The message's annotations, such as web-search citations.
        # OpenAI-format route only.
        getter annotations : Array(JSON::Any)?
        # `stop_reason`, verbatim. Messages route.
        getter stop_reason : String?
        # `stop_sequence`: the stop sequence the turn ended on. Messages route.
        getter stop_sequence : String?

        def initialize(
          @annotations : Array(JSON::Any)? = nil,
          @stop_reason : String? = nil,
          @stop_sequence : String? = nil,
        )
        end

        # Read the view from `raw`, the reply's document on `api`. The Messages
        # route reads its stop fields through the reader the Anthropic family
        # shares, which refuses another route's document; the OpenAI-format route
        # reads its annotations; any other API reads an empty view rather than
        # failing, as upstream's does.
        def self.from_reply(api : String, raw : JSON::Any) : self
          if api == "anthropic.messages"
            stop = Crig::Providers::Anthropic::MessagesStop.read("Xiaomi MiMo", api, raw)
            return new(stop_reason: stop.stop_reason, stop_sequence: stop.stop_sequence)
          end
          return new unless api == "openai.chat"

          new(annotations: Crig::Completion::Options.reply_array(raw, "/choices/0/message/annotations"))
        end
      end
    end
  end
end
