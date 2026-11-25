require "json"
require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../openai/extension"
require "../azure"

module Crig
  module Providers
    module Azure
      # Azure OpenAI's typed request options and reply extras (upstream
      # `providers/azure/extension.rs`, v0.44 #2750). It lives in its own
      # `extension` module because that is the only place a typed view may live
      # (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      #
      # Its options are OpenAI's Chat fields plus Azure's own data sources, on one
      # `"openai.chat"` section — so it **reuses** `OpenAI::ChatOptions` (and the
      # two token-detail views on the reply side) instead of restating them, as
      # upstream's extension imports them.
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name Azure's wire reports.
        PROVIDER = Crig::Providers::Azure::PROVIDER_NAME
        # The request options.
        alias Options = AzureOptions
        # The typed view of a reply.
        alias Extras = AzureExtras
      end

      # Azure OpenAI's request options, sent on Chat Completions. The Chat field
      # setters here write the same field as `#chat`, which replaces every such
      # field set before it.
      struct AzureOptions
        include Crig::Completion::Options::ExtensionOptions

        # Sent on Chat Completions only.
        getter chat : AzureChat

        def initialize(@chat : AzureChat = AzureChat.new)
        end

        # The key the request stores these options under.
        def provider : String
          Extension::PROVIDER
        end

        # The Chat Completions section, which is the only one that reads it.
        def sections : Hash(String, JSON::Any)
          {"openai.chat" => @chat.to_json_value}
        end

        # Send OpenAI's Chat fields `chat`.
        def chat(chat : Crig::Providers::OpenAI::ChatOptions) : self
          self.class.new(@chat.openai(chat))
        end

        # Answer from `source` too, such as an Azure AI Search index.
        def data_source(source : JSON::Any) : self
          self.class.new(@chat.data_source(source))
        end

        # Whether the reply carries log probabilities.
        def logprobs(carries : Bool) : self
          with_openai(&.logprobs(carries))
        end

        # Report the `count` most likely tokens per position.
        def top_logprobs(count : Int32) : self
          with_openai(&.top_logprobs(count))
        end

        # Set the frequency penalty.
        def frequency_penalty(penalty : Float64) : self
          with_openai(&.frequency_penalty(penalty))
        end

        # Set the presence penalty.
        def presence_penalty(penalty : Float64) : self
          with_openai(&.presence_penalty(penalty))
        end

        # Bias token id `token` by `bias`.
        def logit_bias(token : Int32, bias : Int32) : self
          with_openai(&.logit_bias(token, bias))
        end

        # Predict the output as `content`.
        def prediction(content : String) : self
          with_openai(&.prediction(content))
        end

        # Apply `set` to OpenAI's Chat fields.
        private def with_openai(& : Crig::Providers::OpenAI::ChatOptions -> Crig::Providers::OpenAI::ChatOptions) : self
          self.class.new(@chat.openai(yield @chat.openai))
        end
      end

      # The Chat Completions fields Azure takes.
      struct AzureChat
        # OpenAI's Chat fields.
        getter openai : Crig::Providers::OpenAI::ChatOptions
        # The data sources the model answers from, each sent as given.
        getter data_sources : Array(JSON::Any)

        def initialize(
          @openai : Crig::Providers::OpenAI::ChatOptions = Crig::Providers::OpenAI::ChatOptions.new,
          @data_sources : Array(JSON::Any) = [] of JSON::Any,
        )
        end

        def openai(chat : Crig::Providers::OpenAI::ChatOptions) : self
          self.class.new(chat, @data_sources)
        end

        def data_source(source : JSON::Any) : self
          self.class.new(@openai, @data_sources + [source])
        end

        # The object the section carries: OpenAI's Chat fields, then Azure's own.
        def to_json_value : JSON::Any
          fields = @openai.to_json_value.as_h
          unless @data_sources.empty?
            fields["data_sources"] = JSON::Any.new(@data_sources)
          end
          JSON::Any.new(fields)
        end
      end

      # Azure OpenAI's Chat reply fields. Each is nil when the reply lacks it.
      struct AzureExtras
        include Crig::Completion::Options::ReplyExtras

        # The service tier that served the request.
        getter service_tier : String?
        # The backend configuration's fingerprint.
        getter system_fingerprint : String?
        # Prompt token details.
        getter prompt_tokens_details : Crig::Providers::OpenAI::PromptTokensDetails?
        # Completion token details.
        getter completion_tokens_details : Crig::Providers::OpenAI::CompletionTokensDetails?
        # The content filter's verdicts on the prompt, one per prompt.
        getter prompt_filter_results : Array(JSON::Any)?
        # The content filter's verdict on the first choice.
        getter content_filter_results : JSON::Any?

        def initialize(
          @service_tier : String? = nil,
          @system_fingerprint : String? = nil,
          @prompt_tokens_details : Crig::Providers::OpenAI::PromptTokensDetails? = nil,
          @completion_tokens_details : Crig::Providers::OpenAI::CompletionTokensDetails? = nil,
          @prompt_filter_results : Array(JSON::Any)? = nil,
          @content_filter_results : JSON::Any? = nil,
        )
        end

        # Read the view from `raw`, the reply's document. The API is not read:
        # Azure's Chat route carries OpenAI's fields beside its content filter.
        def self.from_reply(api : String, raw : JSON::Any) : self
          fields = Crig::Completion::Options
          new(
            service_tier: fields.reply_text(raw, "/service_tier"),
            system_fingerprint: fields.reply_text(raw, "/system_fingerprint"),
            prompt_tokens_details: fields.reply_typed(raw, "/usage/prompt_tokens_details", Crig::Providers::OpenAI::PromptTokensDetails),
            completion_tokens_details: fields.reply_typed(raw, "/usage/completion_tokens_details", Crig::Providers::OpenAI::CompletionTokensDetails),
            prompt_filter_results: fields.reply_array(raw, "/prompt_filter_results"),
            content_filter_results: fields.reply_field(raw, "/choices/0/content_filter_results"),
          )
        end
      end
    end
  end
end
