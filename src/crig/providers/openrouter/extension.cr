require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../openrouter"

module Crig
  module Providers
    module OpenRouter
      # OpenRouter's typed request options and reply extras (upstream
      # `providers/openrouter/extension.rs`, v0.44 #2750). It lives in its own
      # `extension` module because that is the only place a typed view may live
      # (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      #
      # Every option is in the shared section, so one entry serves the Chat and the
      # Responses route alike. The routing vocabulary itself — `ProviderPreferences`
      # with `ProviderSort`, `ThroughputThreshold`, `MaxPrice` and the rest — was
      # already ported for this provider's request side, so the options reuse it
      # rather than restating it.
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name OpenRouter's wires report and stamp on a reply.
        PROVIDER = Crig::Providers::OpenAI::Wire::Dialects::OPENROUTER.name
        # The request options.
        alias Options = OpenRouterOptions
        # The typed view of a reply.
        alias Extras = OpenRouterExtras
      end

      # OpenRouter's request options, all sent on every route.
      struct OpenRouterOptions
        include Crig::Completion::Options::ExtensionOptions

        # The fields every route takes.
        getter shared : OpenRouterShared

        def initialize(@shared : OpenRouterShared = OpenRouterShared.new)
        end

        # The key the request stores these options under.
        def provider : String
          Extension::PROVIDER
        end

        # The shared section, with the unset options left out.
        def sections : Hash(String, JSON::Any)
          {Crig::Completion::Options::ProviderOptions::SHARED => @shared.to_json_value}
        end

        # Route by `preferences`.
        def provider(preferences : ProviderPreferences) : self
          self.class.new(@shared.provider(preferences))
        end

        # Fall back to `models`, in order, after the request's own model.
        def models(models : ModelFallbacks) : self
          self.class.new(@shared.models(models))
        end

        # Add `plugin`, such as `{"id": "web"}`.
        def plugin(plugin : JSON::Any) : self
          self.class.new(@shared.plugin(plugin))
        end

        # Group the request under session `id`.
        def session_id(id : String) : self
          self.class.new(@shared.session_id(id))
        end

        # Attach the metadata pair `key`, `value`.
        def metadata(key : String, value : String) : self
          self.class.new(@shared.metadata(key, value))
        end

        # Reason but leave the reasoning out of the reply when `exclude`.
        def reasoning_exclude(exclude : Bool) : self
          self.class.new(@shared.reasoning_exclude(exclude))
        end

        # Summarize the reasoning at `summary`.
        def reasoning_summary(summary : ReasoningSummary) : self
          self.class.new(@shared.reasoning_summary(summary))
        end

        # Sample from the `k` most likely tokens.
        def top_k(k : Int32) : self
          self.class.new(@shared.top_k(k))
        end

        # Set the minimum relative token probability.
        def min_p(p : Float64) : self
          self.class.new(@shared.min_p(p))
        end

        # Set top-a sampling.
        def top_a(a : Float64) : self
          self.class.new(@shared.top_a(a))
        end

        # Set the repetition penalty.
        def repetition_penalty(penalty : Float64) : self
          self.class.new(@shared.repetition_penalty(penalty))
        end

        # Name the end user.
        def user(user : String) : self
          self.class.new(@shared.user(user))
        end
      end

      # The fields OpenRouter takes on every route. `top_k` is an `Int32` where
      # upstream takes a `u32`, the same integer-width divergence the other
      # extensions record; a token count never reaches the difference.
      struct OpenRouterShared
        # Which upstream providers may serve the request, and in what order.
        getter provider : ProviderPreferences?
        # The models tried after the request's own, in order.
        getter models : ModelFallbacks?
        # Plugins such as `{"id": "web"}`.
        getter plugins : Array(JSON::Any)
        # Groups requests into one session in OpenRouter's logs.
        getter session_id : String?
        # String pairs attached to the request.
        getter metadata : Hash(String, String)
        # Reasoning fields sent beside the mapped effort. Upstream holds a
        # default-constructed value it skips when empty; here an empty one is
        # `nil`, which writes the same nothing.
        getter reasoning : ReasoningExtra?
        # Sample from the `k` most likely tokens.
        getter top_k : Int32?
        # The minimum probability of a token, relative to the most likely one.
        getter min_p : Float64?
        # Top-a sampling.
        getter top_a : Float64?
        # Penalizes tokens already in the prompt and the output.
        getter repetition_penalty : Float64?
        # A stable id of the end user.
        getter user : String?

        def initialize(
          @provider : ProviderPreferences? = nil,
          @models : ModelFallbacks? = nil,
          @plugins : Array(JSON::Any) = [] of JSON::Any,
          @session_id : String? = nil,
          @metadata : Hash(String, String) = Hash(String, String).new,
          @reasoning : ReasoningExtra? = nil,
          @top_k : Int32? = nil,
          @min_p : Float64? = nil,
          @top_a : Float64? = nil,
          @repetition_penalty : Float64? = nil,
          @user : String? = nil,
        )
        end

        # Route by `preferences`.
        def provider(preferences : ProviderPreferences) : self
          copy(provider: preferences)
        end

        # Fall back to `models`, in order, after the request's own model.
        def models(models : ModelFallbacks) : self
          copy(models: models)
        end

        # Add `plugin`, such as `{"id": "web"}`.
        def plugin(plugin : JSON::Any) : self
          copy(plugins: @plugins + [plugin])
        end

        # Group the request under session `id`.
        def session_id(id : String) : self
          copy(session_id: id)
        end

        # Attach the metadata pair `key`, `value`.
        def metadata(key : String, value : String) : self
          copy(metadata: @metadata.merge({key => value}))
        end

        # Reason but leave the reasoning out of the reply when `exclude`.
        def reasoning_exclude(exclude : Bool) : self
          copy(reasoning: (@reasoning || ReasoningExtra.new).exclude(exclude))
        end

        # Summarize the reasoning at `summary`.
        def reasoning_summary(summary : ReasoningSummary) : self
          copy(reasoning: (@reasoning || ReasoningExtra.new).summary(summary))
        end

        # Sample from the `k` most likely tokens.
        def top_k(k : Int32) : self
          copy(top_k: k)
        end

        # Set the minimum relative token probability.
        def min_p(p : Float64) : self
          copy(min_p: p)
        end

        # Set top-a sampling.
        def top_a(a : Float64) : self
          copy(top_a: a)
        end

        # Set the repetition penalty.
        def repetition_penalty(penalty : Float64) : self
          copy(repetition_penalty: penalty)
        end

        # Name the end user.
        def user(user : String) : self
          copy(user: user)
        end

        # The object the body carries, with the unset options left out. Routing
        # preferences are written as the bare object a request takes under
        # `provider` (not `ProviderPreferences#to_json_value`, which wraps them for
        # `additional_params`).
        # ameba:disable Metrics/CyclomaticComplexity
        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              if preferences = @provider
                json.field "provider" { preferences.to_provider_json.to_json(json) }
              end
              if fallbacks = @models
                json.field "models" { fallbacks.to_json_value.to_json(json) }
              end
              unless @plugins.empty?
                json.field "plugins" { json.array { @plugins.each(&.to_json(json)) } }
              end
              if value = @session_id
                json.field "session_id", value
              end
              unless @metadata.empty?
                json.field "metadata" do
                  json.object do
                    @metadata.keys.sort!.each { |key| json.field key, @metadata[key] }
                  end
                end
              end
              if extra = @reasoning
                json.field "reasoning", extra.to_json_value unless extra.empty?
              end
              if value = @top_k
                json.field "top_k", value
              end
              if value = @min_p
                json.field "min_p", value
              end
              if value = @top_a
                json.field "top_a", value
              end
              if value = @repetition_penalty
                json.field "repetition_penalty", value
              end
              if value = @user
                json.field "user", value
              end
            end
          end
        end

        # ameba:enable Metrics/CyclomaticComplexity

        private def copy(
          provider : ProviderPreferences? = @provider,
          models : ModelFallbacks? = @models,
          plugins : Array(JSON::Any) = @plugins,
          session_id : String? = @session_id,
          metadata : Hash(String, String) = @metadata,
          reasoning : ReasoningExtra? = @reasoning,
          top_k : Int32? = @top_k,
          min_p : Float64? = @min_p,
          top_a : Float64? = @top_a,
          repetition_penalty : Float64? = @repetition_penalty,
          user : String? = @user,
        ) : self
          self.class.new(
            provider, models, plugins, session_id, metadata, reasoning, top_k, min_p, top_a,
            repetition_penalty, user,
          )
        end
      end

      # The `reasoning` fields OpenRouter takes beside the effort or budget the
      # generation options map.
      struct ReasoningExtra
        # Reason, but leave the reasoning out of the reply.
        getter exclude : Bool?
        # How much of the reasoning the reply summarizes.
        getter summary : ReasoningSummary?

        def initialize(@exclude : Bool? = nil, @summary : ReasoningSummary? = nil)
        end

        # Reason but leave the reasoning out of the reply when `exclude`.
        def exclude(exclude : Bool) : self
          self.class.new(exclude, @summary)
        end

        # Summarize the reasoning at `summary`.
        def summary(summary : ReasoningSummary) : self
          self.class.new(@exclude, summary)
        end

        # Whether neither field is set, which writes nothing.
        def empty? : Bool
          @exclude.nil? && @summary.nil?
        end

        # The object the body carries, with the unset fields left out. `false` is a
        # set option ("do not leave it out"), so it is written.
        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              if excluded = @exclude
                json.field "exclude", excluded
              elsif @exclude == false
                json.field "exclude", false
              end
              if value = @summary
                json.field "summary", value.to_wire
              end
            end
          end
        end
      end

      # How much of the reasoning a reply summarizes.
      enum ReasoningSummary
        # The provider decides.
        Auto
        # A short summary.
        Concise
        # A detailed summary.
        Detailed

        # The lower-case word OpenRouter reads.
        def to_wire : String
          case self
          in .auto?     then "auto"
          in .concise?  then "concise"
          in .detailed? then "detailed"
          end
        end
      end

      # A non-empty list of fallback models, written as the bare array a request
      # takes under `models`.
      struct ModelFallbacks
        # The models tried, in order, after the request's own.
        getter models : Array(String)

        # The models tried, in order. Raises when `models` is empty, the case
        # upstream's `Result<Self, EmptyFallbacks>` reports: an empty fallback list
        # is a request the provider rejects, so it cannot be built.
        def initialize(models : Enumerable(String))
          values = models.to_a
          raise EmptyFallbacks.new if values.empty?

          @models = values
        end

        # The fallback list's wire form: a bare array.
        def to_json_value : JSON::Any
          JSON::Any.new(@models.map { |model| JSON::Any.new(model) })
        end
      end

      # A fallback list with no model. Upstream's error type of the same name; the
      # port raises it where upstream returns `Err`.
      class EmptyFallbacks < Exception
        def initialize
          super("model fallbacks need at least one model")
        end
      end

      # OpenRouter's reply fields (upstream `OpenRouterExtras`). Each is nil when
      # the reply lacks it.
      struct OpenRouterExtras
        include Crig::Completion::Options::ReplyExtras

        # The upstream provider that served the request. Chat; Responses when sent.
        getter provider : String?
        # The upstream provider's own finish reason. Chat only.
        getter native_finish_reason : String?
        # The service tier that served the request. Both routes.
        getter service_tier : String?
        # The upstream backend's fingerprint. Chat only.
        getter system_fingerprint : String?
        # The request's cost in credits. Both routes.
        getter cost : Float64?
        # The cost broken down by upstream charge. Both routes, keyed as each route
        # spells them.
        getter cost_details : Hash(String, JSON::Any)?
        # Whether the request ran on the caller's own provider key. Both routes.
        getter is_byok : Bool?
        # Prompt token details: `usage.prompt_tokens_details` on Chat,
        # `usage.input_tokens_details` on Responses.
        getter prompt_tokens_details : JSON::Any?
        # Server tool usage, such as web searches. Chat only.
        getter server_tool_use_details : JSON::Any?
        # OpenRouter's routing metadata. Chat only.
        getter openrouter_metadata : JSON::Any?
        # The message's annotations, such as URL citations. Chat only.
        getter annotations : Array(JSON::Any)?

        def initialize(
          @provider : String? = nil,
          @native_finish_reason : String? = nil,
          @service_tier : String? = nil,
          @system_fingerprint : String? = nil,
          @cost : Float64? = nil,
          @cost_details : Hash(String, JSON::Any)? = nil,
          @is_byok : Bool? = nil,
          @prompt_tokens_details : JSON::Any? = nil,
          @server_tool_use_details : JSON::Any? = nil,
          @openrouter_metadata : JSON::Any? = nil,
          @annotations : Array(JSON::Any)? = nil,
        )
        end

        # Read the view from `raw`, the reply's document on `api`. The Responses
        # route spells the prompt-token details `input_tokens_details`, and carries
        # neither a native finish reason nor the Chat-only fields.
        def self.from_reply(api : String, raw : JSON::Any) : self
          fields = Crig::Completion::Options
          if api == "openai.responses"
            return new(
              provider: fields.reply_text(raw, "/provider"),
              service_tier: fields.reply_text(raw, "/service_tier"),
              cost: fields.reply_number(raw, "/usage/cost"),
              cost_details: fields.reply_object(raw, "/usage/cost_details"),
              is_byok: fields.reply_bool(raw, "/usage/is_byok"),
              prompt_tokens_details: fields.reply_field(raw, "/usage/input_tokens_details"),
            )
          end
          new(
            provider: fields.reply_text(raw, "/provider"),
            native_finish_reason: fields.reply_text(raw, "/choices/0/native_finish_reason"),
            service_tier: fields.reply_text(raw, "/service_tier"),
            system_fingerprint: fields.reply_text(raw, "/system_fingerprint"),
            cost: fields.reply_number(raw, "/usage/cost"),
            cost_details: fields.reply_object(raw, "/usage/cost_details"),
            is_byok: fields.reply_bool(raw, "/usage/is_byok"),
            prompt_tokens_details: fields.reply_field(raw, "/usage/prompt_tokens_details"),
            server_tool_use_details: fields.reply_field(raw, "/usage/server_tool_use_details"),
            openrouter_metadata: fields.reply_field(raw, "/openrouter_metadata"),
            annotations: fields.reply_array(raw, "/choices/0/message/annotations"),
          )
        end
      end
    end
  end
end
