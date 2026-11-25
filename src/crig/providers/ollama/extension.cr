require "json"
require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../ollama"

module Crig
  module Providers
    module Ollama
      # Ollama's typed request options and reply extras (upstream
      # `providers/ollama/extension.rs`, v0.44 #2750). It lives in its own
      # `extension` module because that is the only place a typed view may live
      # (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      #
      # The shared section goes to both routes, the OpenAI-compatible `/v1` and
      # the native `/api/chat`; the `"ollama.chat"` section, with the model
      # parameters, goes to the native route only — which is the route this build
      # has, and the API its wire states. The extras read the fields a native
      # record carries beyond the normalized answer.
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name Ollama's wire reports.
        PROVIDER = Crig::Providers::Ollama::PROVIDER_NAME
        # The request options.
        alias Options = OllamaOptions
        # The typed view of a reply.
        alias Extras = OllamaExtras
      end

      # Ollama's request options.
      struct OllamaOptions
        include Crig::Completion::Options::ExtensionOptions

        # The fields both routes read.
        getter shared : OllamaShared
        # The fields only `/api/chat` reads.
        getter chat : OllamaNative

        def initialize(
          @shared : OllamaShared = OllamaShared.new,
          @chat : OllamaNative = OllamaNative.new,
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
            Crig::Completion::Options::ProviderOptions::SHARED => @shared.to_json_value,
            "ollama.chat"                                      => @chat.to_json_value,
          }
        end

        # How long the daemon keeps the model loaded after the request
        # (`keep_alive`).
        def keep_alive(keep_alive : KeepAlive) : self
          self.class.new(@shared.keep_alive(keep_alive), @chat)
        end

        # The context window, in tokens (`options.num_ctx`).
        def num_ctx(num_ctx : Int64) : self
          self.class.new(@shared, @chat.num_ctx(num_ctx))
        end

        # The prompt tokens kept when the context is shifted (`options.num_keep`).
        def num_keep(num_keep : Int64) : self
          self.class.new(@shared, @chat.num_keep(num_keep))
        end

        # Sample from the `top_k` most likely tokens (`options.top_k`).
        def top_k(top_k : Int64) : self
          self.class.new(@shared, @chat.top_k(top_k))
        end

        # Drop tokens below `min_p` times the likeliest token's probability
        # (`options.min_p`).
        def min_p(min_p : Float64) : self
          self.class.new(@shared, @chat.min_p(min_p))
        end

        # Penalize repeated tokens (`options.repeat_penalty`).
        def repeat_penalty(penalty : Float64) : self
          self.class.new(@shared, @chat.repeat_penalty(penalty))
        end

        # How far back the repeat penalty looks, in tokens (`options.repeat_last_n`).
        def repeat_last_n(last_n : Int64) : self
          self.class.new(@shared, @chat.repeat_last_n(last_n))
        end

        # The model layers offloaded to the GPU (`options.num_gpu`).
        def num_gpu(num_gpu : Int64) : self
          self.class.new(@shared, @chat.num_gpu(num_gpu))
        end

        # The CPU threads generation uses (`options.num_thread`).
        def num_thread(num_thread : Int64) : self
          self.class.new(@shared, @chat.num_thread(num_thread))
        end

        # Return each generated token's log probability (`logprobs`), read back as
        # `OllamaExtras#logprobs`.
        def logprobs(logprobs : Bool) : self
          self.class.new(@shared, @chat.logprobs(logprobs))
        end

        # The most likely alternatives returned beside each token
        # (`top_logprobs`).
        def top_logprobs(top_logprobs : Int64) : self
          self.class.new(@shared, @chat.top_logprobs(top_logprobs))
        end
      end

      # The fields both Ollama routes read.
      struct OllamaShared
        # `keep_alive`.
        getter keep_alive : KeepAlive?

        def initialize(@keep_alive : KeepAlive? = nil)
        end

        # `keep_alive`.
        def keep_alive(keep_alive : KeepAlive) : self
          self.class.new(keep_alive)
        end

        # The object the section carries, with the unset field left out.
        def to_json_value : JSON::Any
          fields = {} of String => JSON::Any
          if keep_alive = @keep_alive
            fields["keep_alive"] = keep_alive.to_json_value
          end
          JSON::Any.new(fields)
        end
      end

      # How long the daemon keeps a model loaded after a request: a duration
      # string such as `"5m"`, or a number of seconds — `0` unloads at once and a
      # negative number keeps it loaded.
      struct KeepAlive
        # Which form this is.
        enum Kind
          # A duration string.
          Duration
          # A number of seconds.
          Seconds
        end

        # The form.
        getter kind : Kind
        # The duration, when `Kind::Duration`.
        getter duration : String?
        # The seconds, when `Kind::Seconds`.
        getter seconds : Int64?

        private def initialize(
          @kind : Kind,
          @duration : String? = nil,
          @seconds : Int64? = nil,
        )
        end

        # A duration string such as `"5m"` or `"1h"`.
        def self.duration(duration : String) : self
          new(Kind::Duration, duration: duration)
        end

        # A number of seconds.
        def self.seconds(seconds : Int64) : self
          new(Kind::Seconds, seconds: seconds)
        end

        # The string or the number the body carries.
        def to_json_value : JSON::Any
          case @kind
          in .duration? then JSON::Any.new(@duration || "")
          in .seconds?  then JSON::Any.new(@seconds || 0_i64)
          end
        end
      end

      # The fields only `/api/chat` reads.
      struct OllamaNative
        # `options`: the model parameters, beside the ones the request and its
        # generation options set.
        getter options : ModelOptions
        # `logprobs`.
        getter logprobs : Bool?
        # `top_logprobs`.
        getter top_logprobs : Int64?

        def initialize(
          @options : ModelOptions = ModelOptions.new,
          @logprobs : Bool? = nil,
          @top_logprobs : Int64? = nil,
        )
        end

        # `options.num_ctx`.
        def num_ctx(num_ctx : Int64) : self
          self.class.new(@options.num_ctx(num_ctx), @logprobs, @top_logprobs)
        end

        # `options.num_keep`.
        def num_keep(num_keep : Int64) : self
          self.class.new(@options.num_keep(num_keep), @logprobs, @top_logprobs)
        end

        # `options.top_k`.
        def top_k(top_k : Int64) : self
          self.class.new(@options.top_k(top_k), @logprobs, @top_logprobs)
        end

        # `options.min_p`.
        def min_p(min_p : Float64) : self
          self.class.new(@options.min_p(min_p), @logprobs, @top_logprobs)
        end

        # `options.repeat_penalty`.
        def repeat_penalty(penalty : Float64) : self
          self.class.new(@options.repeat_penalty(penalty), @logprobs, @top_logprobs)
        end

        # `options.repeat_last_n`.
        def repeat_last_n(last_n : Int64) : self
          self.class.new(@options.repeat_last_n(last_n), @logprobs, @top_logprobs)
        end

        # `options.num_gpu`.
        def num_gpu(num_gpu : Int64) : self
          self.class.new(@options.num_gpu(num_gpu), @logprobs, @top_logprobs)
        end

        # `options.num_thread`.
        def num_thread(num_thread : Int64) : self
          self.class.new(@options.num_thread(num_thread), @logprobs, @top_logprobs)
        end

        # `logprobs`.
        def logprobs(logprobs : Bool) : self
          self.class.new(@options, logprobs, @top_logprobs)
        end

        # `top_logprobs`.
        def top_logprobs(top_logprobs : Int64) : self
          self.class.new(@options, @logprobs, top_logprobs)
        end

        # The object the section carries, with the unset fields left out and an
        # empty `options` object omitted; `false` is a set value, so it is
        # written.
        def to_json_value : JSON::Any
          fields = {} of String => JSON::Any
          fields["options"] = @options.to_json_value unless @options.empty?
          unless @logprobs.nil?
            fields["logprobs"] = JSON::Any.new(@logprobs)
          end
          unless @top_logprobs.nil?
            fields["top_logprobs"] = JSON::Any.new(@top_logprobs)
          end
          JSON::Any.new(fields)
        end
      end

      # The model parameters `/api/chat` reads in `options`. `temperature`,
      # `num_predict`, `top_p`, `seed` and `stop` are not here: the request and its
      # generation options set them.
      struct ModelOptions
        # `num_ctx`.
        getter num_ctx : Int64?
        # `num_keep`.
        getter num_keep : Int64?
        # `top_k`.
        getter top_k : Int64?
        # `min_p`.
        getter min_p : Float64?
        # `repeat_penalty`.
        getter repeat_penalty : Float64?
        # `repeat_last_n`.
        getter repeat_last_n : Int64?
        # `num_gpu`.
        getter num_gpu : Int64?
        # `num_thread`.
        getter num_thread : Int64?

        def initialize(
          @num_ctx : Int64? = nil,
          @num_keep : Int64? = nil,
          @top_k : Int64? = nil,
          @min_p : Float64? = nil,
          @repeat_penalty : Float64? = nil,
          @repeat_last_n : Int64? = nil,
          @num_gpu : Int64? = nil,
          @num_thread : Int64? = nil,
        )
        end

        # `num_ctx`.
        def num_ctx(num_ctx : Int64) : self
          self.class.new(num_ctx, @num_keep, @top_k, @min_p, @repeat_penalty, @repeat_last_n, @num_gpu, @num_thread)
        end

        # `num_keep`.
        def num_keep(num_keep : Int64) : self
          self.class.new(@num_ctx, num_keep, @top_k, @min_p, @repeat_penalty, @repeat_last_n, @num_gpu, @num_thread)
        end

        # `top_k`.
        def top_k(top_k : Int64) : self
          self.class.new(@num_ctx, @num_keep, top_k, @min_p, @repeat_penalty, @repeat_last_n, @num_gpu, @num_thread)
        end

        # `min_p`.
        def min_p(min_p : Float64) : self
          self.class.new(@num_ctx, @num_keep, @top_k, min_p, @repeat_penalty, @repeat_last_n, @num_gpu, @num_thread)
        end

        # `repeat_penalty`.
        def repeat_penalty(penalty : Float64) : self
          self.class.new(@num_ctx, @num_keep, @top_k, @min_p, penalty, @repeat_last_n, @num_gpu, @num_thread)
        end

        # `repeat_last_n`.
        def repeat_last_n(last_n : Int64) : self
          self.class.new(@num_ctx, @num_keep, @top_k, @min_p, @repeat_penalty, last_n, @num_gpu, @num_thread)
        end

        # `num_gpu`.
        def num_gpu(num_gpu : Int64) : self
          self.class.new(@num_ctx, @num_keep, @top_k, @min_p, @repeat_penalty, @repeat_last_n, num_gpu, @num_thread)
        end

        # `num_thread`.
        def num_thread(num_thread : Int64) : self
          self.class.new(@num_ctx, @num_keep, @top_k, @min_p, @repeat_penalty, @repeat_last_n, @num_gpu, num_thread)
        end

        # Whether no parameter is set, which keeps the object out of the body.
        def empty? : Bool
          @num_ctx.nil? && @num_keep.nil? && @top_k.nil? && @min_p.nil? &&
            @repeat_penalty.nil? && @repeat_last_n.nil? && @num_gpu.nil? && @num_thread.nil?
        end

        # The object the body carries, with the unset parameters left out.
        def to_json_value : JSON::Any
          fields = {} of String => JSON::Any
          unless @num_ctx.nil?
            fields["num_ctx"] = JSON::Any.new(@num_ctx)
          end
          unless @num_keep.nil?
            fields["num_keep"] = JSON::Any.new(@num_keep)
          end
          unless @top_k.nil?
            fields["top_k"] = JSON::Any.new(@top_k)
          end
          unless @min_p.nil?
            fields["min_p"] = JSON::Any.new(@min_p)
          end
          unless @repeat_penalty.nil?
            fields["repeat_penalty"] = JSON::Any.new(@repeat_penalty)
          end
          unless @repeat_last_n.nil?
            fields["repeat_last_n"] = JSON::Any.new(@repeat_last_n)
          end
          unless @num_gpu.nil?
            fields["num_gpu"] = JSON::Any.new(@num_gpu)
          end
          unless @num_thread.nil?
            fields["num_thread"] = JSON::Any.new(@num_thread)
          end
          JSON::Any.new(fields)
        end
      end

      # The fields of an `/api/chat` record Rig does not normalize, read from the
      # whole reply or a stream's final record. A `/v1` reply carries only `model`
      # and leaves the rest nil.
      struct OllamaExtras
        include Crig::Completion::Options::ReplyExtras

        # `model`, on both routes.
        getter model : String?
        # `created_at`.
        getter created_at : String?
        # `done_reason` as the daemon spells it (`stop`, `length`, ...).
        getter done_reason : String?
        # `total_duration`, in nanoseconds.
        getter total_duration : Int64?
        # `load_duration`, in nanoseconds.
        getter load_duration : Int64?
        # `prompt_eval_duration`, in nanoseconds.
        getter prompt_eval_duration : Int64?
        # `eval_duration`, in nanoseconds.
        getter eval_duration : Int64?
        # `prompt_eval_count`.
        getter prompt_eval_count : Int64?
        # `prompt_eval_cached_count`: the prompt tokens read from the cache.
        getter prompt_eval_cached_count : Int64?
        # `eval_count`.
        getter eval_count : Int64?
        # `logprobs`, when `OllamaOptions#logprobs` asked for them.
        getter logprobs : Array(Logprob)?

        def initialize(
          @model : String? = nil,
          @created_at : String? = nil,
          @done_reason : String? = nil,
          @total_duration : Int64? = nil,
          @load_duration : Int64? = nil,
          @prompt_eval_duration : Int64? = nil,
          @eval_duration : Int64? = nil,
          @prompt_eval_count : Int64? = nil,
          @prompt_eval_cached_count : Int64? = nil,
          @eval_count : Int64? = nil,
          @logprobs : Array(Logprob)? = nil,
        )
        end

        # Read the view from `raw`, the record's document. Its fields sit beside
        # the normalized answer, so the read states no API and reads an empty view
        # — not an error — from a document that lacks them. A field of another
        # shape is an error, as upstream's `Deserialize` makes it.
        def self.from_reply(_api : String, raw : JSON::Any) : self
          fields = Crig::Completion::Options
          new(
            model: fields.reply_text(raw, "/model"),
            created_at: fields.reply_text(raw, "/created_at"),
            done_reason: fields.reply_text(raw, "/done_reason"),
            total_duration: fields.reply_number(raw, "/total_duration").try(&.to_i64),
            load_duration: fields.reply_number(raw, "/load_duration").try(&.to_i64),
            prompt_eval_duration: fields.reply_number(raw, "/prompt_eval_duration").try(&.to_i64),
            eval_duration: fields.reply_number(raw, "/eval_duration").try(&.to_i64),
            prompt_eval_count: fields.reply_number(raw, "/prompt_eval_count").try(&.to_i64),
            prompt_eval_cached_count: fields.reply_number(raw, "/prompt_eval_cached_count").try(&.to_i64),
            eval_count: fields.reply_number(raw, "/eval_count").try(&.to_i64),
            logprobs: fields.reply_array(raw, "/logprobs").try do |items|
              items.map { |item| Logprob.from_json(item.to_json) }
            end,
          )
        end
      end

      # One generated token's log probability.
      struct Logprob
        include JSON::Serializable

        # `token`.
        getter token : String? = nil
        # `logprob`.
        getter logprob : Float64? = nil
        # `bytes`, the token's UTF-8 bytes.
        getter bytes : Array(Int64)? = nil
        # `top_logprobs`, the likeliest alternatives, when
        # `OllamaOptions#top_logprobs` asked for them.
        getter top_logprobs : Array(Logprob)? = nil

        def initialize(
          @token : String? = nil,
          @logprob : Float64? = nil,
          @bytes : Array(Int64)? = nil,
          @top_logprobs : Array(Logprob)? = nil,
        )
        end
      end
    end
  end
end
