require "json"
require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../together"

module Crig
  module Providers
    module Together
      # Together AI's typed request options and reply extras (upstream
      # `providers/together/extension.rs`, v0.44 #2750). It lives in its own
      # `extension` module because that is the only place a typed view may live
      # (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      #
      # One route takes the options, so they all sit in the shared section, and
      # the extras are what the reply warns about and the first choice's
      # reasoning.
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name Together AI's wire reports.
        PROVIDER = Crig::Providers::Together::PROVIDER_NAME
        # The request options.
        alias Options = TogetherOptions
        # The typed view of a reply.
        alias Extras = TogetherExtras
      end

      # Together AI's request options.
      struct TogetherOptions
        include Crig::Completion::Options::ExtensionOptions

        # The fields every route takes.
        getter shared : TogetherShared

        def initialize(@shared : TogetherShared = TogetherShared.new)
        end

        # The key the request stores these options under.
        def provider : String
          Extension::PROVIDER
        end

        # The shared section, with the unset options left out.
        def sections : Hash(String, JSON::Any)
          {Crig::Completion::Options::ProviderOptions::SHARED => @shared.to_json_value}
        end

        # Pass `key`, `value` to the model's chat template, such as
        # `enable_thinking`.
        def chat_template_kwarg(key : String, value : JSON::Any) : self
          self.class.new(@shared.chat_template_kwarg(key, value))
        end

        # Sample from the `k` most likely tokens.
        def top_k(k : Int32) : self
          self.class.new(@shared.top_k(k))
        end

        # Set the minimum relative token probability.
        def min_p(p : Float64) : self
          self.class.new(@shared.min_p(p))
        end

        # Set the repetition penalty.
        def repetition_penalty(penalty : Float64) : self
          self.class.new(@shared.repetition_penalty(penalty))
        end

        # Screen the request with moderation model `model`.
        def safety_model(model : String) : self
          self.class.new(@shared.safety_model(model))
        end
      end

      # The fields Together AI takes.
      struct TogetherShared
        # Arguments to the model's chat template, such as `enable_thinking`.
        getter chat_template_kwargs : Hash(String, JSON::Any)
        # Sample from the `k` most likely tokens.
        getter top_k : Int32?
        # The minimum probability of a token, relative to the most likely one.
        getter min_p : Float64?
        # Penalizes tokens already in the prompt and the output.
        getter repetition_penalty : Float64?
        # The moderation model that screens the request.
        getter safety_model : String?

        def initialize(
          @chat_template_kwargs : Hash(String, JSON::Any) = Hash(String, JSON::Any).new,
          @top_k : Int32? = nil,
          @min_p : Float64? = nil,
          @repetition_penalty : Float64? = nil,
          @safety_model : String? = nil,
        )
        end

        def chat_template_kwarg(key : String, value : JSON::Any) : self
          self.class.new(@chat_template_kwargs.merge({key => value}), @top_k, @min_p, @repetition_penalty, @safety_model)
        end

        def top_k(k : Int32) : self
          self.class.new(@chat_template_kwargs, k, @min_p, @repetition_penalty, @safety_model)
        end

        def min_p(p : Float64) : self
          self.class.new(@chat_template_kwargs, @top_k, p, @repetition_penalty, @safety_model)
        end

        def repetition_penalty(penalty : Float64) : self
          self.class.new(@chat_template_kwargs, @top_k, @min_p, penalty, @safety_model)
        end

        def safety_model(model : String) : self
          self.class.new(@chat_template_kwargs, @top_k, @min_p, @repetition_penalty, model)
        end

        # The object the body carries, with the unset options left out.
        def to_json_value : JSON::Any
          fields = {} of String => JSON::Any
          unless @chat_template_kwargs.empty?
            fields["chat_template_kwargs"] = JSON::Any.new(@chat_template_kwargs)
          end
          if value = @top_k
            fields["top_k"] = JSON::Any.new(value.to_i64)
          end
          if value = @min_p
            fields["min_p"] = JSON::Any.new(value)
          end
          if value = @repetition_penalty
            fields["repetition_penalty"] = JSON::Any.new(value)
          end
          if value = @safety_model
            fields["safety_model"] = JSON::Any.new(value)
          end
          JSON::Any.new(fields)
        end
      end

      # Together AI's reply fields. Each is nil when the reply lacks it.
      struct TogetherExtras
        include Crig::Completion::Options::ReplyExtras

        # Warnings about the request.
        getter warnings : Array(JSON::Any)?
        # The first choice's reasoning.
        getter reasoning : String?

        def initialize(@warnings : Array(JSON::Any)? = nil, @reasoning : String? = nil)
        end

        # Read the view from `raw`, the reply's document. The API is not read:
        # Together's fields sit where its Chat route puts them.
        def self.from_reply(api : String, raw : JSON::Any) : self
          fields = Crig::Completion::Options
          new(
            warnings: fields.reply_array(raw, "/warnings"),
            reasoning: fields.reply_text(raw, "/choices/0/message/reasoning"),
          )
        end
      end
    end
  end
end
