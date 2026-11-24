require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../llamacpp"

module Crig
  module Providers
    module LlamaCpp
      # llama.cpp's typed request options and reply extras (upstream
      # `providers/llamacpp/extension.rs`, v0.44 #2750), in its own `extension`
      # module because that is the only place a typed view may live (Guarantee 3).
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name llama.cpp's wire reports and stamps on a
        # reply.
        PROVIDER = Crig::Providers::OpenAI::Wire::Dialects::LLAMACPP.name
        # The request options.
        alias Options = LlamaCppOptions
        # The typed view of a reply.
        alias Extras = LlamaCppExtras
      end

      # How a reply carries the reasoning. The words are kebab-case, which is
      # `deepseek-legacy`'s only spelling.
      enum ReasoningFormat
        # Left in the content.
        None
        # In `reasoning_content`.
        Deepseek
        # In `reasoning_content`, and in the content's `<think>` tags too.
        DeepseekLegacy
        # As the server's template decides.
        Auto

        # The kebab-case word `llama-server` reads.
        def to_wire : String
          case self
          in .none?            then "none"
          in .deepseek?        then "deepseek"
          in .deepseek_legacy? then "deepseek-legacy"
          in .auto?            then "auto"
          end
        end
      end

      # llama.cpp's request options, all sent on every route.
      struct LlamaCppOptions
        include Crig::Completion::Options::ExtensionOptions

        # Arguments to the model's chat template, such as `enable_thinking`.
        getter chat_template_kwargs : Hash(String, JSON::Any)
        # How the reply carries the reasoning.
        getter reasoning_format : ReasoningFormat?
        # How many of the most likely tokens to report per position.
        getter n_probs : Int32?
        # The samplers, in the order they run.
        getter samplers : Array(String)
        # Sample from the `k` most likely tokens.
        getter top_k : Int32?
        # The minimum probability of a token, relative to the most likely one.
        getter min_p : Float64?
        # Locally typical sampling.
        getter typical_p : Float64?
        # Mirostat sampling: 0 off, 1 Mirostat, 2 Mirostat 2.0.
        getter mirostat : Int32?
        # Mirostat's target entropy.
        getter mirostat_tau : Float64?
        # Mirostat's learning rate.
        getter mirostat_eta : Float64?
        # The server slot that runs the request.
        getter id_slot : Int32?
        # Whether every streamed chunk carries timings.
        getter timings_per_token : Bool?

        def initialize(
          @chat_template_kwargs : Hash(String, JSON::Any) = Hash(String, JSON::Any).new,
          @reasoning_format : ReasoningFormat? = nil,
          @n_probs : Int32? = nil,
          @samplers : Array(String) = [] of String,
          @top_k : Int32? = nil,
          @min_p : Float64? = nil,
          @typical_p : Float64? = nil,
          @mirostat : Int32? = nil,
          @mirostat_tau : Float64? = nil,
          @mirostat_eta : Float64? = nil,
          @id_slot : Int32? = nil,
          @timings_per_token : Bool? = nil,
        )
        end

        # llama.cpp.
        def provider : String
          Extension::PROVIDER
        end

        # The shared section, with the unset options left out.
        def sections : Hash(String, JSON::Any)
          {Crig::Completion::Options::ProviderOptions::SHARED => JSON::Any.new(shared_fields)}
        end

        # The shared section's fields, in upstream's order.
        private def shared_fields : Hash(String, JSON::Any)
          shared = {} of String => JSON::Any
          unless @chat_template_kwargs.empty?
            shared["chat_template_kwargs"] = JSON::Any.new(@chat_template_kwargs)
          end
          if format = @reasoning_format
            shared["reasoning_format"] = JSON::Any.new(format.to_wire)
          end
          put_count(shared, "n_probs", @n_probs)
          unless @samplers.empty?
            shared["samplers"] = JSON::Any.new(@samplers.map { |sampler| JSON::Any.new(sampler) })
          end
          put_count(shared, "top_k", @top_k)
          put_float(shared, "min_p", @min_p)
          put_float(shared, "typical_p", @typical_p)
          put_count(shared, "mirostat", @mirostat)
          put_float(shared, "mirostat_tau", @mirostat_tau)
          put_float(shared, "mirostat_eta", @mirostat_eta)
          put_count(shared, "id_slot", @id_slot)
          # `false` is a set option ("do not send timings per chunk").
          if timings = @timings_per_token
            shared["timings_per_token"] = JSON::Any.new(timings)
          elsif @timings_per_token == false
            shared["timings_per_token"] = JSON::Any.new(false)
          end
          shared
        end

        private def put_count(shared : Hash(String, JSON::Any), key : String, value : Int32?) : Nil
          shared[key] = JSON::Any.new(value.to_i64) if value
        end

        private def put_float(shared : Hash(String, JSON::Any), key : String, value : Float64?) : Nil
          shared[key] = JSON::Any.new(value) if value
        end

        # Pass `key`, `value` to the model's chat template.
        def chat_template_kwarg(key : String, value : JSON::Any) : self
          kwargs = @chat_template_kwargs.dup
          kwargs[key] = value
          replacing(chat_template_kwargs: kwargs)
        end

        # Carry the reasoning as `format`.
        def reasoning_format(format : ReasoningFormat) : self
          replacing(reasoning_format: format)
        end

        # Report the `count` most likely tokens per position.
        def n_probs(count : Int32) : self
          replacing(n_probs: count)
        end

        # Run `samplers`, in order.
        def samplers(samplers : Array(String)) : self
          replacing(samplers: samplers)
        end

        # Sample from the `k` most likely tokens.
        def top_k(k : Int32) : self
          replacing(top_k: k)
        end

        # Set the minimum relative token probability.
        def min_p(p : Float64) : self
          replacing(min_p: p)
        end

        # Set locally typical sampling.
        def typical_p(p : Float64) : self
          replacing(typical_p: p)
        end

        # Set the Mirostat version: 0 off, 1 or 2.
        def mirostat(version : Int32) : self
          replacing(mirostat: version)
        end

        # Set Mirostat's target entropy.
        def mirostat_tau(tau : Float64) : self
          replacing(mirostat_tau: tau)
        end

        # Set Mirostat's learning rate.
        def mirostat_eta(eta : Float64) : self
          replacing(mirostat_eta: eta)
        end

        # Run the request on server slot `slot`.
        def id_slot(slot : Int32) : self
          replacing(id_slot: slot)
        end

        # Whether every streamed chunk carries timings.
        def timings_per_token(per_token : Bool) : self
          replacing(timings_per_token: per_token)
        end

        # A copy with one field replaced (Crystal has no `copy_with`).
        private def replacing(
          chat_template_kwargs : Hash(String, JSON::Any) = @chat_template_kwargs,
          reasoning_format : ReasoningFormat? = @reasoning_format,
          n_probs : Int32? = @n_probs,
          samplers : Array(String) = @samplers,
          top_k : Int32? = @top_k,
          min_p : Float64? = @min_p,
          typical_p : Float64? = @typical_p,
          mirostat : Int32? = @mirostat,
          mirostat_tau : Float64? = @mirostat_tau,
          mirostat_eta : Float64? = @mirostat_eta,
          id_slot : Int32? = @id_slot,
          timings_per_token : Bool? = @timings_per_token,
        ) : self
          self.class.new(
            chat_template_kwargs,
            reasoning_format,
            n_probs,
            samplers,
            top_k,
            min_p,
            typical_p,
            mirostat,
            mirostat_tau,
            mirostat_eta,
            id_slot,
            timings_per_token,
          )
        end
      end

      # llama.cpp's reply fields, each nil when the reply lacks it.
      struct LlamaCppExtras
        include Crig::Completion::Options::ReplyExtras

        # How long the prompt and the completion took.
        getter timings : Timings?

        def initialize(@timings : Timings? = nil)
        end

        # Read the view from `raw`, the reply's document on `api`. `api` is not
        # read: `llama-server` reports timings on both of its routes. A `timings`
        # object of the wrong shape is an error, as upstream's `Deserialize` makes
        # it.
        def self.from_reply(api : String, raw : JSON::Any) : self
          field = Crig::Completion::Options.reply_field(raw, "/timings")
          return new if field.nil?

          object = field.as_h? || raise JSON::ParseException.new("/timings is an object", 0, 0)
          new(Timings.from_value(object))
        end
      end

      # How long a `llama-server` request took.
      struct Timings
        # Prompt tokens reused from the cache.
        getter cache_n : Int64?
        # Prompt tokens evaluated.
        getter prompt_n : Int64?
        # Milliseconds spent on the prompt.
        getter prompt_ms : Float64?
        # Milliseconds per prompt token.
        getter prompt_per_token_ms : Float64?
        # Prompt tokens per second.
        getter prompt_per_second : Float64?
        # Tokens generated.
        getter predicted_n : Int64?
        # Milliseconds spent generating.
        getter predicted_ms : Float64?
        # Milliseconds per generated token.
        getter predicted_per_token_ms : Float64?
        # Generated tokens per second.
        getter predicted_per_second : Float64?

        def initialize(
          @cache_n : Int64? = nil,
          @prompt_n : Int64? = nil,
          @prompt_ms : Float64? = nil,
          @prompt_per_token_ms : Float64? = nil,
          @prompt_per_second : Float64? = nil,
          @predicted_n : Int64? = nil,
          @predicted_ms : Float64? = nil,
          @predicted_per_token_ms : Float64? = nil,
          @predicted_per_second : Float64? = nil,
        )
        end

        # The timings a reply states, or an error when one is not the shape it
        # claims.
        def self.from_value(object : Hash(String, JSON::Any)) : self
          new(
            cache_n: count(object, "cache_n"),
            prompt_n: count(object, "prompt_n"),
            prompt_ms: duration(object, "prompt_ms"),
            prompt_per_token_ms: duration(object, "prompt_per_token_ms"),
            prompt_per_second: duration(object, "prompt_per_second"),
            predicted_n: count(object, "predicted_n"),
            predicted_ms: duration(object, "predicted_ms"),
            predicted_per_token_ms: duration(object, "predicted_per_token_ms"),
            predicted_per_second: duration(object, "predicted_per_second"),
          )
        end

        private def self.count(object : Hash(String, JSON::Any), key : String) : Int64?
          value = object[key]?
          return if value.nil? || value.raw.nil?
          return value.as_i64 if value.raw.is_a?(Int64)

          raise JSON::ParseException.new("timings.#{key} is a whole number", 0, 0)
        end

        private def self.duration(object : Hash(String, JSON::Any), key : String) : Float64?
          value = object[key]?
          return if value.nil? || value.raw.nil?
          return value.as_f if value.raw.is_a?(Float64)
          return value.as_i.to_f if value.raw.is_a?(Int64)

          raise JSON::ParseException.new("timings.#{key} is a number", 0, 0)
        end
      end
    end
  end
end
