require "../../catalog/catalog"
require "../../completion/options/mapping"
require "../../completion/options/option_map"
require "../../completion/options/option_fields"
require "../../completion/options/reasoning"
require "./wire/dialects"
require "./completion"

module Crig::Providers::OpenAI
  # How the OpenAI dialect answers a request's generation options (pinned
  # `providers/openai/options.rs`): Chat Completions per dialect, and the model
  # facts Chat and Responses share, which the catalog holds — whether a model
  # reasons, the effort levels it takes, its sampling rule and its prompt cache.
  #
  # Every OpenAI-compatible dialect the port carries answers here; only a
  # gateway rig does not know, and the dialects whose own wire answers first
  # (Cohere's and Ollama's native routes), keep refusing an option rather than
  # dropping it.
  module Options
    alias C = Crig::Completion
    alias O = Crig::Completion::Options
    alias Mapping = Crig::Completion::Options::Mapping
    alias OptionMap = Crig::Completion::Options::OptionMap

    # The catalog entry of OpenAI's `model`, read past a `vendor/` prefix. Nil
    # for a model the catalog does not list (an Azure deployment, a fine-tune).
    def self.spec(model : String) : Crig::Catalog::ModelSpec?
      Crig::Catalog::Catalog.lookup(
        Crig::Providers::OpenAI::Wire::Dialects::OPENAI.name,
        name_of(model),
      )
    end

    # Whether OpenAI's `model` reasons, as its catalog entry says; for an
    # unlisted id, by its name.
    def self.reasons(model : String) : Bool?
      spec = spec(model)
      return spec.reasoning.supported? if spec

      named_reasons(model)
    end

    # A `vendor/` prefix is the gateway's, not the model's.
    private def self.name_of(model : String) : String
      model.split('/').last
    end

    # Whether `model` reasons by its id alone: GPT-5 and later, and the
    # o-series; false for an earlier numbered GPT; nil for an id naming neither.
    private def self.named_reasons(model : String) : Bool?
      return true if named_reasoning?(model)

      gpt_version(model) ? false : nil
    end

    # The GPT generation `model` names (`gpt-5.5-pro` is `{5, 5}`), or nil.
    private def self.gpt_version(model : String) : Tuple(Int32, Int32)?
      name = name_of(model)
      return unless name.starts_with?("gpt-")

      rest = name.lchop("gpt-")
      major_digits = leading_digits(rest)
      major = major_digits.to_i?
      return unless major

      minor = 0
      if (tail = rest[major_digits.size..]?) && tail.starts_with?(".")
        minor = leading_digits(tail[1..]).to_i? || 0
      end
      {major, minor}
    end

    # The digits `text` starts with (empty when it starts with none).
    private def self.leading_digits(text : String) : String
      text.each_char.take_while(&.ascii_number?).join
    end

    # Whether `model`'s id names an OpenAI reasoning model: a single-digit GPT
    # major of 5 or more, or `o` and a digit.
    private def self.named_reasoning?(model : String) : Bool
      name = name_of(model)
      gpt = false
      if name.starts_with?("gpt-")
        major = name.lchop("gpt-").split(/[.\-]/).first?
        gpt = true if major && major.size == 1 && (major.to_i? || 0) >= 5
      end
      gpt || named_o_series?(name)
    end

    # Whether `name` is `o` and a digit, then its end, a digit or a hyphen.
    private def self.named_o_series?(name : String) : Bool
      chars = name.chars
      return false unless chars[0]? == 'o' && chars[1]?.try(&.ascii_number?)

      next_char = chars[2]?
      next_char.nil? || next_char == '-' || next_char.ascii_number?
    end

    # Whether an unlisted reasoning model can turn reasoning off: not the
    # o-series, a `-pro` model or GPT-5 itself.
    private def self.named_can_disable?(model : String) : Bool
      name = name_of(model)
      gpt_5_0 = name == "gpt-5" || name.starts_with?("gpt-5-")
      pro = name.ends_with?("-pro") || name.includes?("-pro-")
      !(named_o_series?(name) || pro || gpt_5_0)
    end

    # Whether an unlisted model can turn reasoning off on Responses: not the
    # o-series, a `-pro` model, GPT-5 itself, GPT-6 Astra or GPT-6.1 Sol.
    private def self.named_responses_can_disable?(model : String) : Bool
      name = name_of(model)
      o_series = named_reasons(model) == true && gpt_version(model).nil?
      pro = name.ends_with?("-pro") || name.includes?("-pro-")
      !(o_series || pro || gpt_version(model) == {5, 0} ||
        name.starts_with?(GPT_6_ASTRA) || name.starts_with?(GPT_6_1_SOL))
    end

    # `top_p` for a model whose catalog entry gives no sampling rule, by its id.
    private def self.named_top_p(model : String, top_p : Float64, reasoning_off : Bool) : Mapping
      return send("top_p", top_p) unless named_reasons(model) == true

      if !named_responses_can_disable?(model)
        Mapping.unsupported("this model takes no sampling parameters")
      elsif gpt_version(model) == {5, 5}
        Mapping.unsupported("GPT-5.5 rejects `top_p`")
      elsif reasoning_off
        send("top_p", top_p)
      else
        Mapping.unsupported("a reasoning model takes `top_p` only at effort `none`")
      end
    end

    # `top_p` by the model's catalog sampling rule.
    def self.top_p(model : String, top_p : Float64, reasoning : C::Options::Reasoning?) : Mapping
      spec = spec(model)
      reasoning_off = if reasoning
                        reasoning.kind.off?
                      else
                        !spec.nil? && spec.reasoning.can_disable? && spec.reasoning.default.nil?
                      end
      unless spec
        return named_top_p(model, top_p, reasoning_off)
      end
      return send("top_p", top_p) unless spec.reasoning.supported?

      case spec.sampling
      when Crig::Catalog::Sampling::Any
        send("top_p", top_p)
      when Crig::Catalog::Sampling::ReasoningOff
        if reasoning_off
          send("top_p", top_p)
        else
          Mapping.unsupported("a reasoning model takes `top_p` only at effort `none`")
        end
      when Crig::Catalog::Sampling::Never
        Mapping.unsupported("this model takes no sampling parameters")
      else
        named_top_p(model, top_p, reasoning_off)
      end
    end

    # `stop` on Chat Completions: at most 4 sequences, and none on a reasoning
    # model at any effort.
    def self.stop(model : String, stop : Array(String)) : Mapping
      return Mapping.unsupported("an OpenAI reasoning model takes no `stop`") if reasons(model) == true

      stop_list(stop, 4, "stop")
    end

    # `verbosity`: a model that does not reason takes only `medium`, its
    # default, so `Medium` sends nothing there and the other levels are refused.
    def self.verbosity(model : String, verbosity : C::Options::Verbosity, send_block : C::Options::Verbosity -> Mapping) : Mapping
      case reasons(model)
      when false
        verbosity.medium? ? Mapping.omit("`medium` is the model's only verbosity") : Mapping.unsupported("this model takes only `medium` verbosity")
      else
        send_block.call(verbosity)
      end
    end

    # Why OpenAI's `model` cannot turn reasoning off, or nil when it can (or
    # does not reason).
    def self.off_refusal(model : String) : Mapping?
      spec = spec(model)
      can_disable = if spec
                      spec.reasoning.can_disable?
                    else
                      reasons(model) != true || named_can_disable?(model)
                    end
      Mapping.unsupported("this model cannot turn reasoning off") unless can_disable
    end

    # Whether `model`'s prompt cache takes `prompt_cache_options` (GPT-5.6 and
    # later).
    def self.caches_by_options?(model : String) : Bool
      spec = spec(model)
      return spec.compat.prompt_cache_options? if spec

      version = gpt_version(model)
      !version.nil? && version >= {5, 6}
    end

    # OpenAI's prompt cache retention for `model`, from the retentions its
    # catalog entry honours.
    def self.cache(model : String, cache : C::Options::CacheRetention, long : Mapping) : Mapping
      options = caches_by_options?(model)
      honour = honours?(model, cache)
      case cache
      in .none?
        if options
          send_object("prompt_cache_options", {"mode" => "explicit"})
        else
          Mapping.unsupported("prompt caching is always on before GPT-5.6")
        end
      in .short?
        if options
          Mapping.omit("30 minutes is the only retention from GPT-5.6 on")
        elsif !honour
          Mapping.unsupported("this model keeps its prompt cache for 24 hours only")
        else
          send("prompt_cache_retention", "in_memory")
        end
      in .long?
        if options
          long
        elsif honour
          send("prompt_cache_retention", "24h")
        else
          Mapping.unsupported("this model has no extended cache retention")
        end
      end
    end

    # Whether `model`'s cache honours `retention`: the retentions its catalog
    # entry lists, else `short` only for a listed model with none, else the
    # generation's own rule.
    private def self.honours?(model : String, retention : C::Options::CacheRetention) : Bool
      spec = spec(model)
      listed = spec.try(&.caching.retention)
      if listed && !listed.empty?
        return listed.includes?(retention)
      end
      return retention.short? if listed

      version = gpt_version(model)
      case retention
      in .short? then version != {5, 5}
      in .long?  then !version.nil? && (version == {4, 1} || version[0] == 5)
      in .none?  then false
      end
    end

    # Why `model` cannot take `effort`, from its catalog levels, or nil when it
    # can or the catalog does not list it.
    def self.effort_refusal(model : String, effort : C::Options::Effort) : Mapping?
      level_refusal(spec(model), effort)
    end

    # The same, for a spec already read (xAI's rows are its own vendor's).
    private def self.level_refusal(spec : Crig::Catalog::ModelSpec?, effort : C::Options::Effort) : Mapping?
      return unless spec
      return if spec.reasoning.levels.includes?(effort)

      Mapping.unsupported("this model has no `#{effort.to_wire}` effort level")
    end

    # xAI's catalog entry for `model` (the `xai` vendor).
    def self.xai_spec(model : String) : Crig::Catalog::ModelSpec?
      Crig::Catalog::Catalog.lookup(Crig::Providers::OpenAI::Wire::Dialects::XAI.name, model)
    end

    # Whether xAI's `model` reasons as its catalog entry says; a Grok model the
    # catalog does not list reasons unless its id says `non-reasoning`.
    def self.grok_reasons?(model : String) : Bool
      spec = xai_spec(model)
      spec ? spec.reasoning.supported? : !model.includes?("non-reasoning")
    end

    # xAI's `reasoning` on either route: an effort level (no `minimal` or `max`),
    # `none` where the model can turn reasoning off, a budget refused.
    def self.xai_reasoning(model : String, reasoning : C::Options::Reasoning, effort_block : String -> Mapping) : Mapping
      spec = xai_spec(model)
      case reasoning.kind
      in .off?
        if spec.try(&.reasoning.can_disable?)
          effort_block.call("none")
        elsif grok_reasons?(model)
          Mapping.unsupported("a reasoning Grok model cannot turn reasoning off")
        else
          Mapping.omit("the model does not reason")
        end
      in .effort?
        effort = reasoning.effort
        return Mapping.unsupported("xAI takes an effort level, not a budget") unless effort
        if effort.minimal? || effort.max?
          Mapping.unsupported("xAI has no `#{effort.to_wire}` effort level")
        else
          level_refusal(spec, effort) || effort_block.call(effort.to_wire)
        end
      in .budget?
        Mapping.unsupported("xAI takes an effort level, not a budget")
      end
    end

    # xAI's `service_tier`: the default and priority tiers only.
    def self.xai_tier(tier : C::Options::ServiceTier) : Mapping
      case tier
      in .default?, .priority? then send("service_tier", tier.to_wire)
      in .auto?, .flex?        then Mapping.unsupported("xAI takes the default and priority tiers only")
      end
    end

    # A cache the provider keeps without being asked, for a fixed time: `Short`
    # is honoured by sending nothing, the rest refused.
    def self.automatic_cache(cache : C::Options::CacheRetention) : Mapping
      case cache
      in .short? then Mapping.omit("the provider caches prompts automatically")
      in .none?  then Mapping.unsupported("automatic caching cannot be turned off per request")
      in .long?  then Mapping.unsupported("the provider has no longer retention")
      end
    end

    # How the Chat Completions wire answers `fields` for xAI.
    def self.xai_options(model : String, fields : C::Options::OptionFields) : OptionMap
      OptionMap.new(
        reasoning: Mapping.of(fields.reasoning) { |reasoning| xai_reasoning(model, reasoning, ->(effort : String) { send("reasoning_effort", effort) }) },
        cache: Mapping.of(fields.cache) { |cache| automatic_cache(cache) },
        service_tier: Mapping.of(fields.service_tier) { |tier| xai_tier(tier) },
        verbosity: Mapping.of(fields.verbosity) { |_| Mapping.unsupported("xAI has no verbosity setting") },
        parallel_tool_calls: Mapping.of(fields.parallel_tool_calls) { |parallel| send("parallel_tool_calls", parallel) },
        top_p: Mapping.of(fields.top_p) { |top_p| send("top_p", top_p) },
        seed: Mapping.of(fields.seed) { |_| Mapping.unsupported("unverified for xai") },
        stop: Mapping.of_stop(fields.stop) do |stop|
          if grok_reasons?(model)
            Mapping.unsupported("a reasoning Grok model takes no stop sequences")
          else
            stop_list(stop, nil, "stop")
          end
        end,
      )
    end

    # How xAI's Responses route answers `fields`: the same reasoning, cache and
    # tier answers, verbosity refused by that route, and no seed or stop.
    def self.xai_responses_options(model : String, fields : C::Options::OptionFields) : OptionMap
      unsupported = "xAI's Responses API does not support it"
      OptionMap.new(
        reasoning: Mapping.of(fields.reasoning) { |reasoning| xai_reasoning(model, reasoning, ->(effort : String) { reasoning_object(effort) }) },
        cache: Mapping.of(fields.cache) { |cache| automatic_cache(cache) },
        service_tier: Mapping.of(fields.service_tier) { |tier| xai_tier(tier) },
        verbosity: Mapping.of(fields.verbosity) { |_| Mapping.unsupported(unsupported) },
        parallel_tool_calls: Mapping.of(fields.parallel_tool_calls) { |parallel| send("parallel_tool_calls", parallel) },
        top_p: Mapping.of(fields.top_p) { |top_p| send("top_p", top_p) },
        seed: Mapping.of(fields.seed) { |_| Mapping.unsupported(unsupported) },
        stop: Mapping.of_stop(fields.stop) { |_| Mapping.unsupported(unsupported) },
      )
    end

    # Every option refused for `reason` (upstream `refuse_all`): a set option
    # is unsupported, an unset one answers `nothing`.
    def self.refuse_all(fields : C::Options::OptionFields, reason : String) : OptionMap
      refuse = ->(set : Bool) { set ? Mapping.unsupported(reason) : Mapping.nothing }
      OptionMap.new(
        reasoning: refuse.call(!fields.reasoning.nil?),
        cache: refuse.call(!fields.cache.nil?),
        service_tier: refuse.call(!fields.service_tier.nil?),
        verbosity: refuse.call(!fields.verbosity.nil?),
        parallel_tool_calls: refuse.call(!fields.parallel_tool_calls.nil?),
        top_p: refuse.call(!fields.top_p.nil?),
        seed: refuse.call(!fields.seed.nil?),
        stop: refuse.call(!fields.stop.empty?),
      )
    end

    # A gateway dialect's catalog row for `model`, or nil when the catalog does
    # not list it.
    def self.catalog_spec(dialect : String, model : String) : Crig::Catalog::ModelSpec?
      Crig::Catalog::Catalog.lookup(dialect, model)
    end

    # The reasoning a gateway dialect's catalog row gives for `model`
    # (upstream `listed_reasoning`), or nil when the catalog does not list it or
    # the row marks a reasoning model but lists none of its options — which says
    # nothing a gateway's request can be checked against.
    def self.listed_reasoning(dialect : String, model : String) : Crig::Catalog::ReasoningSupport?
      support = catalog_spec(dialect, model).try(&.reasoning) || return
      lists_options = !support.levels.empty? || !support.budget.nil? || support.can_disable?
      support if !support.supported? || lists_options
    end

    # Why `dialect`'s `model` cannot take `reasoning`, as its catalog row says
    # (the check `ModelSpec#validate` makes), or nil when it can or
    # `listed_reasoning` gives no row.
    def self.catalog_refusal(dialect : String, model : String, reasoning : C::Options::Reasoning) : Mapping?
      support = listed_reasoning(dialect, model) || return
      message = support.refusal(reasoning)
      message ? Mapping.unsupported(message) : nil
    end

    # `reasoning_effort` for `reasoning` on a dialect whose catalog rows decide
    # the levels a model takes and whether it can turn reasoning off, `none` for
    # `Off`; a model the catalog does not list takes every value.
    def self.catalog_effort(
      dialect : String,
      model : String,
      reasoning : C::Options::Reasoning,
      budget : String,
    ) : Mapping
      return Mapping.unsupported(budget) if reasoning.kind.budget?

      catalog_refusal(dialect, model, reasoning) || case reasoning.kind
      in .effort?
        effort = reasoning.effort
        return Mapping.unsupported("the reasoning option names no effort level") unless effort

        send("reasoning_effort", effort.to_wire)
      in .off?
        send("reasoning_effort", "none")
      in .budget?
        Mapping.unsupported(budget)
      end
    end

    # The upstreams that cache OpenRouter prompts automatically, by `vendor/`
    # prefix.
    AUTOMATIC_UPSTREAMS = ["openai/", "deepseek/", "x-ai/", "groq/"]

    # OpenRouter's `cache`, shared by its Chat and Responses routes: a top-level
    # marker for an upstream that takes one, nothing for one that caches by
    # itself.
    def self.openrouter_cache(model : String, cache : C::Options::CacheRetention) : Mapping
      automatic = AUTOMATIC_UPSTREAMS.any? { |prefix| model.starts_with?(prefix) }
      case cache
      in .none?
        automatic ? Mapping.unsupported("this upstream caches automatically and cannot be stopped") : Mapping.omit("no cache marker is sent")
      in .short?
        automatic ? Mapping.omit("this upstream caches automatically") : send_object("cache_control", {"type" => "ephemeral"})
      in .long?
        if automatic
          Mapping.unsupported("this upstream has no one-hour cache retention")
        else
          send_object("cache_control", {"type" => "ephemeral", "ttl" => "1h"})
        end
      end
    end

    # OpenRouter's `reasoning` object, shared by its two routes. `Off` is
    # refused where the upstream's row lists its reasoning options and none
    # turns reasoning off.
    def self.openrouter_reasoning(model : String, reasoning : C::Options::Reasoning) : Mapping
      case reasoning.kind
      in .off?
        if openrouter_cannot_disable?(model)
          Mapping.unsupported("this upstream cannot turn reasoning off")
        else
          send_object("reasoning", {"effort" => "none"})
        end
      in .effort?
        effort = reasoning.effort
        return Mapping.unsupported("the reasoning option names no effort level") unless effort

        send_object("reasoning", {"effort" => effort.to_wire})
      in .budget?
        if model.starts_with?("openai/") || model.starts_with?("x-ai/")
          Mapping.unsupported("this upstream takes an effort level, not a budget")
        else
          Mapping.send(JSON::Any.new({
            "reasoning" => JSON::Any.new({
              "max_tokens" => JSON::Any.new((reasoning.tokens || 0).to_i64),
            }),
          }))
        end
      end
    end

    # Whether OpenRouter's `model` row lists reasoning options and none turns
    # reasoning off.
    private def self.openrouter_cannot_disable?(model : String) : Bool
      support = listed_reasoning(Crig::Providers::OpenAI::Wire::Dialects::OPENROUTER.name, model)
      !!support.try { |row| row.supported? && !row.can_disable? }
    end

    # OpenRouter's `service_tier`, which has no `auto` value.
    def self.openrouter_tier(tier : C::Options::ServiceTier) : Mapping
      case tier
      in .auto?     then Mapping.omit("requests use the standard tier unless one is named")
      in .default?  then send("service_tier", "default")
      in .flex?     then send("service_tier", "flex")
      in .priority? then send("service_tier", "priority")
      end
    end

    # How the Chat Completions wire answers `fields` for OpenRouter.
    def self.openrouter_options(model : String, fields : C::Options::OptionFields) : OptionMap
      OptionMap.new(
        reasoning: Mapping.of(fields.reasoning) { |reasoning| openrouter_reasoning(model, reasoning) },
        cache: Mapping.of(fields.cache) { |cache| openrouter_cache(model, cache) },
        service_tier: Mapping.of(fields.service_tier) { |tier| openrouter_tier(tier) },
        verbosity: Mapping.of(fields.verbosity) { |verbosity| send("verbosity", verbosity.to_wire) },
        parallel_tool_calls: Mapping.of(fields.parallel_tool_calls) { |parallel| send("parallel_tool_calls", parallel) },
        top_p: Mapping.of(fields.top_p) { |top_p| send("top_p", top_p) },
        seed: Mapping.of(fields.seed) { |seed| send("seed", seed) },
        stop: Mapping.of_stop(fields.stop) { |stop| stop_list(stop, 4, "stop") },
      )
    end

    # How OpenRouter's Responses contract answers `fields`: its Chat reasoning
    # and tiers, the options door for an OpenAI upstream that takes one, and no
    # seed or stop.
    def self.openrouter_responses_options(model : String, fields : C::Options::OptionFields) : OptionMap
      OptionMap.new(
        reasoning: Mapping.of(fields.reasoning) { |reasoning| openrouter_reasoning(model, reasoning) },
        cache: Mapping.of(fields.cache) do |cache|
          if cache.none? && model.starts_with?("openai/") && caches_by_options?(model.split('/').last)
            send_object("prompt_cache_options", {"mode" => "explicit"})
          else
            openrouter_cache(model, cache)
          end
        end,
        service_tier: Mapping.of(fields.service_tier) { |tier| openrouter_tier(tier) },
        verbosity: Mapping.of(fields.verbosity) { |verbosity| send_object("text", {"verbosity" => verbosity.to_wire}) },
        parallel_tool_calls: Mapping.of(fields.parallel_tool_calls) { |parallel| send("parallel_tool_calls", parallel) },
        top_p: Mapping.of(fields.top_p) { |top_p| send("top_p", top_p) },
        seed: Mapping.of(fields.seed) { |_| Mapping.unsupported("Responses has no seed parameter") },
        stop: Mapping.of_stop(fields.stop) { |_| Mapping.unsupported("Responses has no stop parameter") },
      )
    end

    # Mistral: an effort level from its catalog rows, `random_seed`, the two
    # tiers it takes, and automatic caching.
    def self.mistral_options(model : String, fields : C::Options::OptionFields) : OptionMap
      OptionMap.new(
        reasoning: Mapping.of(fields.reasoning) do |reasoning|
          catalog_effort(Crig::Providers::OpenAI::Wire::Dialects::MISTRAL.name, model, reasoning, "Mistral takes an effort level, not a budget")
        end,
        cache: Mapping.of(fields.cache) { |cache| automatic_cache(cache) },
        service_tier: Mapping.of(fields.service_tier) do |tier|
          case tier
          in .auto?             then send("service_tier", "auto")
          in .default?          then send("service_tier", "standard_only")
          in .flex?, .priority? then Mapping.unsupported("Mistral takes the `auto` and standard tiers only")
          end
        end,
        verbosity: Mapping.of(fields.verbosity) { |_| Mapping.unsupported("Mistral has no verbosity setting") },
        parallel_tool_calls: Mapping.of(fields.parallel_tool_calls) { |parallel| send("parallel_tool_calls", parallel) },
        top_p: Mapping.of(fields.top_p) { |top_p| send("top_p", top_p) },
        seed: Mapping.of(fields.seed) { |seed| send("random_seed", seed) },
        stop: Mapping.of_stop(fields.stop) { |stop| stop_list(stop, nil, "stop") },
      )
    end

    # Groq: an effort level from its catalog rows (a GPT-OSS id the catalog does
    # not list cannot turn reasoning off), its four tiers, and a 4-sequence stop.
    def self.groq_options(model : String, fields : C::Options::OptionFields) : OptionMap
      dialect = Crig::Providers::OpenAI::Wire::Dialects::GROQ.name
      OptionMap.new(
        reasoning: Mapping.of(fields.reasoning) do |reasoning|
          # An id the catalog does not list keeps the name rule.
          if reasoning.kind.off? && model.includes?("gpt-oss") && catalog_spec(dialect, model).nil?
            Mapping.unsupported("GPT-OSS cannot turn reasoning off")
          else
            catalog_effort(dialect, model, reasoning, "Groq takes an effort level, not a budget")
          end
        end,
        cache: Mapping.of(fields.cache) { |cache| automatic_cache(cache) },
        service_tier: Mapping.of(fields.service_tier) do |tier|
          case tier
          in .auto?     then send("service_tier", "auto")
          in .default?  then send("service_tier", "on_demand")
          in .flex?     then send("service_tier", "flex")
          in .priority? then send("service_tier", "performance")
          end
        end,
        verbosity: Mapping.of(fields.verbosity) { |_| Mapping.unsupported("Groq has no verbosity setting") },
        parallel_tool_calls: Mapping.of(fields.parallel_tool_calls) { |parallel| send("parallel_tool_calls", parallel) },
        top_p: Mapping.of(fields.top_p) { |top_p| send("top_p", top_p) },
        seed: Mapping.of(fields.seed) { |seed| send("seed", seed) },
        stop: Mapping.of_stop(fields.stop) { |stop| stop_list(stop, 4, "stop") },
      )
    end

    # Together: a reasoning switch with `low`/`medium`/`high`, automatic
    # caching, and nothing service-tier shaped.
    def self.together_options(fields : C::Options::OptionFields) : OptionMap
      OptionMap.new(
        reasoning: Mapping.of(fields.reasoning) do |reasoning|
          case reasoning.kind
          in .off?
            Mapping.send(JSON::Any.new({
              "reasoning" => JSON::Any.new({"enabled" => JSON::Any.new(false)}),
            }))
          in .effort?
            effort = reasoning.effort
            if effort && (effort.low? || effort.medium? || effort.high?)
              Mapping.send(JSON::Any.new({
                "reasoning"        => JSON::Any.new({"enabled" => JSON::Any.new(true)}),
                "reasoning_effort" => JSON::Any.new(effort.to_wire),
              }))
            else
              Mapping.unsupported("Together has no `#{effort.try(&.to_wire) || "none"}` effort level")
            end
          in .budget?
            Mapping.unsupported("Together takes an effort level, not a budget")
          end
        end,
        cache: Mapping.of(fields.cache) { |cache| automatic_cache(cache) },
        service_tier: Mapping.of(fields.service_tier) { |_| Mapping.unsupported("Together has no service tiers") },
        verbosity: Mapping.of(fields.verbosity) { |_| Mapping.unsupported("Together has no verbosity setting") },
        parallel_tool_calls: Mapping.of(fields.parallel_tool_calls) { |_| Mapping.unsupported("unverified for together") },
        top_p: Mapping.of(fields.top_p) { |top_p| send("top_p", top_p) },
        seed: Mapping.of(fields.seed) { |seed| send("seed", seed) },
        stop: Mapping.of_stop(fields.stop) { |stop| stop_list(stop, nil, "stop") },
      )
    end

    # Venice: an effort level from its catalog rows, a cache retention it names,
    # and a 4-sequence stop.
    def self.venice_options(model : String, fields : C::Options::OptionFields) : OptionMap
      OptionMap.new(
        reasoning: Mapping.of(fields.reasoning) do |reasoning|
          catalog_effort(Crig::Providers::OpenAI::Wire::Dialects::VENICE.name, model, reasoning, "Venice takes an effort level, not a budget")
        end,
        cache: Mapping.of(fields.cache) do |cache|
          case cache
          in .none?  then Mapping.unsupported("Venice caching cannot be turned off per request")
          in .short? then send("prompt_cache_retention", "default")
          in .long?  then send("prompt_cache_retention", "24h")
          end
        end,
        service_tier: Mapping.of(fields.service_tier) { |_| Mapping.unsupported("Venice has no service tiers") },
        verbosity: Mapping.of(fields.verbosity) { |_| Mapping.unsupported("Venice has no verbosity setting") },
        parallel_tool_calls: Mapping.of(fields.parallel_tool_calls) { |parallel| send("parallel_tool_calls", parallel) },
        top_p: Mapping.of(fields.top_p) { |top_p| send("top_p", top_p) },
        seed: Mapping.of(fields.seed) { |seed| send("seed", seed) },
        stop: Mapping.of_stop(fields.stop) { |stop| stop_list(stop, 4, "stop") },
      )
    end

    # Moonshot: Kimi K2.6 turns thinking off, Kimi K3 takes an effort level, an
    # implicit cache with a TTL, and stop sequences of at most 32 bytes.
    def self.moonshot_options(model : String, fields : C::Options::OptionFields) : OptionMap
      unverified = "unverified for moonshot"
      name = model.split('/').last
      k3 = name.starts_with?(Crig::Providers::Moonshot::KIMI_K3)
      k2_6 = name.starts_with?(Crig::Providers::Moonshot::KIMI_K2_6)
      OptionMap.new(
        reasoning: Mapping.of(fields.reasoning) do |reasoning|
          case reasoning.kind
          in .off?
            if k2_6
              send_object("thinking", {"type" => "disabled"})
            else
              Mapping.unsupported("this model cannot turn thinking off")
            end
          in .effort?
            effort = reasoning.effort
            if k3 && effort && (effort.low? || effort.high? || effort.max?)
              send("reasoning_effort", effort.to_wire)
            else
              Mapping.unsupported("this model takes no such effort level")
            end
          in .budget?
            Mapping.unsupported("Moonshot takes an effort level, not a budget")
          end
        end,
        cache: Mapping.of(fields.cache) do |cache|
          case cache
          in .none?  then Mapping.unsupported("Moonshot caching cannot be turned off per request")
          in .short? then send_object("prompt_cache_options", {"mode" => "implicit", "ttl" => "5m"})
          in .long?  then send_object("prompt_cache_options", {"mode" => "implicit", "ttl" => "1h"})
          end
        end,
        service_tier: Mapping.of(fields.service_tier) { |_| Mapping.unsupported(unverified) },
        verbosity: Mapping.of(fields.verbosity) { |_| Mapping.unsupported(unverified) },
        parallel_tool_calls: Mapping.of(fields.parallel_tool_calls) { |_| Mapping.unsupported(unverified) },
        top_p: Mapping.of(fields.top_p) { |_| Mapping.unsupported(unverified) },
        seed: Mapping.of(fields.seed) { |_| Mapping.unsupported(unverified) },
        stop: Mapping.of_stop(fields.stop) do |stop|
          if stop.any? { |sequence| sequence.bytesize > 32 }
            Mapping.unsupported("Moonshot takes stop sequences of at most 32 bytes")
          else
            stop_list(stop, 5, "stop")
          end
        end,
      )
    end

    # Z.AI: GLM 4 models switch thinking on and off, later models take an effort
    # level, `top_p` from 0.01 to 1.0, and a 4-sequence stop.
    def self.zai_options(model : String, fields : C::Options::OptionFields) : OptionMap
      unsupported = "Z.AI has no such parameter"
      toggle_only = model.starts_with?("glm-4")
      OptionMap.new(
        reasoning: Mapping.of(fields.reasoning) do |reasoning|
          case reasoning.kind
          in .off?
            send_object("thinking", {"type" => "disabled"})
          in .effort?
            effort = reasoning.effort
            if !toggle_only && effort && (effort.low? || effort.high? || effort.max?)
              Mapping.send(JSON::Any.new({
                "thinking"         => JSON::Any.new({"type" => JSON::Any.new("enabled")}),
                "reasoning_effort" => JSON::Any.new(effort.to_wire),
              }))
            else
              Mapping.unsupported("this model takes no such effort level")
            end
          in .budget?
            Mapping.unsupported("Z.AI takes an effort level, not a budget")
          end
        end,
        cache: Mapping.of(fields.cache) { |cache| automatic_cache(cache) },
        service_tier: Mapping.of(fields.service_tier) { |_| Mapping.unsupported(unsupported) },
        verbosity: Mapping.of(fields.verbosity) { |_| Mapping.unsupported(unsupported) },
        parallel_tool_calls: Mapping.of(fields.parallel_tool_calls) { |_| Mapping.unsupported(unsupported) },
        top_p: Mapping.of(fields.top_p) do |top_p|
          if (0.01..1.0).includes?(top_p)
            send("top_p", top_p)
          else
            Mapping.unsupported("Z.AI takes `top_p` from 0.01 to 1.0")
          end
        end,
        seed: Mapping.of(fields.seed) { |_| Mapping.unsupported(unsupported) },
        stop: Mapping.of_stop(fields.stop) { |stop| stop_list(stop, 4, "stop") },
      )
    end

    # Perplexity: only `sonar-deep-research` takes an effort level, and `top_p`
    # is the one sampling option it documents.
    def self.perplexity_options(model : String, fields : C::Options::OptionFields) : OptionMap
      unsupported = "Perplexity does not support it"
      deep_research = model.starts_with?("sonar-deep-research")
      OptionMap.new(
        reasoning: Mapping.of(fields.reasoning) do |reasoning|
          effort = reasoning.effort
          if reasoning.kind.effort? && deep_research && effort && (effort.low? || effort.medium? || effort.high?)
            send("reasoning_effort", effort.to_wire)
          else
            Mapping.unsupported("only `sonar-deep-research` takes a reasoning effort, `low` to `high`")
          end
        end,
        cache: Mapping.of(fields.cache) { |_| Mapping.unsupported(unsupported) },
        service_tier: Mapping.of(fields.service_tier) { |_| Mapping.unsupported(unsupported) },
        verbosity: Mapping.of(fields.verbosity) { |_| Mapping.unsupported(unsupported) },
        parallel_tool_calls: Mapping.of(fields.parallel_tool_calls) { |_| Mapping.unsupported(unsupported) },
        top_p: Mapping.of(fields.top_p) { |top_p| send("top_p", top_p) },
        seed: Mapping.of(fields.seed) { |_| Mapping.unsupported("unverified for perplexity") },
        stop: Mapping.of_stop(fields.stop) { |stop| stop_list(stop, nil, "stop") },
      )
    end

    # MiniMax: M3 switches thinking on and off, M3.1 Flash takes an adaptive
    # effort level, and prompts are cached passively.
    def self.minimax_options(model : String, fields : C::Options::OptionFields) : OptionMap
      unsupported = "MiniMax does not support it"
      name = model.downcase
      flash = name.starts_with?("minimax-m3.1")
      m3 = !flash && name.starts_with?("minimax-m3")
      OptionMap.new(
        reasoning: Mapping.of(fields.reasoning) do |reasoning|
          case reasoning.kind
          in .off?
            if m3
              send_object("thinking", {"type" => "disabled"})
            else
              Mapping.unsupported("thinking cannot be disabled on this model")
            end
          in .effort?
            effort = reasoning.effort
            if effort.try(&.minimal?)
              Mapping.unsupported("MiniMax has no `minimal` effort level")
            elsif flash && effort
              Mapping.send(JSON::Any.new({
                "thinking"         => JSON::Any.new({"type" => JSON::Any.new("adaptive")}),
                "reasoning_effort" => JSON::Any.new(effort.to_wire),
              }))
            else
              Mapping.unsupported("this model takes no effort level")
            end
          in .budget?
            Mapping.unsupported(unsupported)
          end
        end,
        cache: Mapping.of(fields.cache) do |cache|
          cache.short? ? Mapping.omit("MiniMax caches prompts passively") : Mapping.unsupported(unsupported)
        end,
        service_tier: Mapping.of(fields.service_tier) { |_| Mapping.unsupported(unsupported) },
        verbosity: Mapping.of(fields.verbosity) { |_| Mapping.unsupported(unsupported) },
        parallel_tool_calls: Mapping.of(fields.parallel_tool_calls) { |_| Mapping.unsupported("unverified for minimax") },
        top_p: Mapping.of(fields.top_p) { |top_p| send("top_p", top_p) },
        seed: Mapping.of(fields.seed) { |_| Mapping.unsupported("unverified for minimax") },
        stop: Mapping.of_stop(fields.stop) { |stop| stop_list(stop, nil, "stop") },
      )
    end

    # llama.cpp: an effort level (`Off` is `none`), `cache_prompt: false` for an
    # explicit `None`, and no tiers or verbosity.
    def self.llamacpp_options(fields : C::Options::OptionFields) : OptionMap
      OptionMap.new(
        reasoning: Mapping.of(fields.reasoning) do |reasoning|
          case reasoning.kind
          in .budget? then Mapping.unsupported("llama.cpp sets a reasoning budget per server, not per request")
          in .off?    then send("reasoning_effort", "none")
          in .effort? then send("reasoning_effort", reasoning.effort.try(&.to_wire) || "none")
          end
        end,
        cache: Mapping.of(fields.cache) do |cache|
          case cache
          in .none?  then send("cache_prompt", false)
          in .short? then Mapping.omit("llama-server reuses the prompt cache")
          in .long?  then Mapping.unsupported("llama.cpp has no cache retention")
          end
        end,
        service_tier: Mapping.of(fields.service_tier) { |_| Mapping.unsupported("llama.cpp has no service tiers") },
        verbosity: Mapping.of(fields.verbosity) { |_| Mapping.unsupported("llama.cpp has no verbosity setting") },
        parallel_tool_calls: Mapping.of(fields.parallel_tool_calls) { |parallel| send("parallel_tool_calls", parallel) },
        top_p: Mapping.of(fields.top_p) { |top_p| send("top_p", top_p) },
        seed: Mapping.of(fields.seed) { |seed| send("seed", seed) },
        stop: Mapping.of_stop(fields.stop) { |stop| stop_list(stop, nil, "stop") },
      )
    end

    # DeepSeek: thinking on/off with `low`/`high`/`max` effort, a disk cache that
    # is always on, and at most 16 stop sequences.
    def self.deepseek_options(fields : C::Options::OptionFields) : OptionMap
      undocumented = "DeepSeek does not document this parameter"
      OptionMap.new(
        reasoning: Mapping.of(fields.reasoning) do |reasoning|
          case reasoning.kind
          in .off?
            send_object("thinking", {"type" => "disabled"})
          in .budget?
            Mapping.unsupported("DeepSeek takes an effort level, not a budget")
          in .effort?
            effort = reasoning.effort
            if effort && (effort.low? || effort.high? || effort.max?)
              Mapping.send(JSON::Any.new({
                "thinking"         => JSON::Any.new({"type" => JSON::Any.new("enabled")}),
                "reasoning_effort" => JSON::Any.new(effort.to_wire),
              }))
            else
              Mapping.unsupported("DeepSeek takes `low`, `high` and `max`, not `#{effort.try(&.to_wire) || "none"}`")
            end
          end
        end,
        cache: Mapping.of(fields.cache) do |cache|
          cache.short? ? Mapping.omit("the disk cache is always on") : Mapping.unsupported("the disk cache is always on, with a fixed retention")
        end,
        service_tier: Mapping.of(fields.service_tier) { |_| Mapping.unsupported(undocumented) },
        verbosity: Mapping.of(fields.verbosity) { |_| Mapping.unsupported(undocumented) },
        parallel_tool_calls: Mapping.of(fields.parallel_tool_calls) { |_| Mapping.unsupported(undocumented) },
        top_p: Mapping.of(fields.top_p) { |top_p| send("top_p", top_p) },
        seed: Mapping.of(fields.seed) { |_| Mapping.unsupported(undocumented) },
        stop: Mapping.of_stop(fields.stop) { |stop| stop_list(stop, 16, "stop") },
      )
    end

    # Xiaomi MiMo: thinking on or off only, an implicit cache, `top_p` only while
    # thinking is off, and at most 4 stop sequences.
    def self.xiaomimimo_options(fields : C::Options::OptionFields) : OptionMap
      unsupported = "MiMo does not support it"
      thinking_off = fields.reasoning.try(&.kind.off?) || false
      OptionMap.new(
        reasoning: Mapping.of(fields.reasoning) do |reasoning|
          if reasoning.kind.off?
            send_object("thinking", {"type" => "disabled"})
          else
            Mapping.unsupported("MiMo takes only thinking enabled or disabled")
          end
        end,
        cache: Mapping.of(fields.cache) do |cache|
          cache.short? ? Mapping.omit("MiMo caches prompts implicitly") : Mapping.unsupported(unsupported)
        end,
        service_tier: Mapping.of(fields.service_tier) { |_| Mapping.unsupported(unsupported) },
        verbosity: Mapping.of(fields.verbosity) { |_| Mapping.unsupported(unsupported) },
        parallel_tool_calls: Mapping.of(fields.parallel_tool_calls) { |_| Mapping.unsupported("MiMo has no `parallel_tool_calls` parameter") },
        top_p: Mapping.of(fields.top_p) do |top_p|
          thinking_off ? send("top_p", top_p) : Mapping.unsupported("MiMo fixes `top_p` at 0.95 while thinking")
        end,
        seed: Mapping.of(fields.seed) { |_| Mapping.unsupported("MiMo has no `seed` parameter") },
        stop: Mapping.of_stop(fields.stop) { |stop| stop_list(stop, 4, "stop") },
      )
    end

    # How the Chat Completions wire answers `fields` for the OpenAI dialect (and
    # Azure's, which passes its `api-version`).
    def self.chat_options(model : String, fields : C::Options::OptionFields, api_version : String? = nil) : OptionMap
      spec = spec(model)
      azure = !api_version.nil?
      # rig's default Azure `api-version` predates these fields.
      dated = false
      if version = api_version
        dated = version <= Crig::Providers::OpenAI::Wire::Dialects::AZURE_DEFAULT_API_VERSION
      end
      refuse_dated = -> { Mapping.unsupported("unverified on Azure `api-version` #{Crig::Providers::OpenAI::Wire::Dialects::AZURE_DEFAULT_API_VERSION}; set a later one") }
      OptionMap.new(
        reasoning: Mapping.of(fields.reasoning) do |reasoning|
          if dated
            refuse_dated.call
          else
            chat_reasoning(model, spec, reasoning, azure)
          end
        end,
        cache: Mapping.of(fields.cache) do |cache|
          if dated
            refuse_dated.call
          else
            cache(model, cache, Mapping.unsupported("Chat Completions has no longer retention from GPT-5.6 on"))
          end
        end,
        service_tier: Mapping.of(fields.service_tier) do |tier|
          azure ? Mapping.unsupported("unverified for azure.openai") : send("service_tier", tier.to_wire)
        end,
        verbosity: Mapping.of(fields.verbosity) do |verbosity|
          if dated
            refuse_dated.call
          else
            verbosity(model, verbosity, ->(value : C::Options::Verbosity) { send("verbosity", value.to_wire) })
          end
        end,
        parallel_tool_calls: Mapping.of(fields.parallel_tool_calls) { |parallel| send("parallel_tool_calls", parallel) },
        top_p: Mapping.of(fields.top_p) { |top_p| top_p(model, top_p, fields.reasoning) },
        seed: Mapping.of(fields.seed) { |seed| send("seed", seed) },
        stop: Mapping.of_stop(fields.stop) { |stop| stop(model, stop) },
      )
    end

    # The ChatGPT backend's answers: an effort level only, a 24 hour cache, the
    # two service tiers it takes, and no `top_p`, `seed` or `stop`.
    def self.codex_options(fields : C::Options::OptionFields) : OptionMap
      unsupported = "the ChatGPT backend does not take it"
      OptionMap.new(
        reasoning: Mapping.of(fields.reasoning) do |reasoning|
          case reasoning.kind
          in .budget? then Mapping.unsupported("the ChatGPT backend takes an effort level, not a budget")
          in .off?    then reasoning_object("none")
          in .effort? then reasoning_object(reasoning.effort.try(&.to_wire) || "none")
          end
        end,
        cache: Mapping.of(fields.cache) do |cache|
          if cache.long?
            Mapping.omit("the backend keeps prompts for 24 hours")
          else
            Mapping.unsupported("the ChatGPT backend keeps prompts for 24 hours")
          end
        end,
        service_tier: Mapping.of(fields.service_tier) do |tier|
          case tier
          in .flex?, .priority? then send("service_tier", tier.to_wire)
          in .auto?, .default?  then Mapping.unsupported(unsupported)
          end
        end,
        verbosity: Mapping.of(fields.verbosity) { |verbosity| send_object("text", {"verbosity" => verbosity.to_wire}) },
        parallel_tool_calls: Mapping.of(fields.parallel_tool_calls) { |parallel| send("parallel_tool_calls", parallel) },
        top_p: Mapping.of(fields.top_p) { |_| Mapping.unsupported(unsupported) },
        seed: Mapping.of(fields.seed) { |_| Mapping.unsupported(unsupported) },
        stop: Mapping.of_stop(fields.stop) { |_| Mapping.unsupported(unsupported) },
      )
    end

    # Copilot's codex models: an effort level (no `minimal`, no `none`), a
    # 24 hour cache it echoes, `top_p`, and nothing else.
    def self.copilot_responses_options(fields : C::Options::OptionFields) : OptionMap
      unverified = "unverified for copilot"
      OptionMap.new(
        reasoning: Mapping.of(fields.reasoning) do |reasoning|
          case reasoning.kind
          in .budget? then Mapping.unsupported("Copilot takes an effort level, not a budget")
          in .off?    then Mapping.unsupported("Copilot's codex models cannot turn reasoning off")
          in .effort?
            if reasoning.effort.try(&.minimal?)
              Mapping.unsupported("Copilot's codex models have no `minimal` effort")
            else
              reasoning_object(reasoning.effort.try(&.to_wire) || "")
            end
          end
        end,
        cache: Mapping.of(fields.cache) do |cache|
          if cache.long?
            Mapping.omit("Copilot echoes a 24 hour retention")
          else
            Mapping.unsupported(unverified)
          end
        end,
        service_tier: Mapping.of(fields.service_tier) { |_| Mapping.unsupported(unverified) },
        verbosity: Mapping.of(fields.verbosity) { |_| Mapping.unsupported(unverified) },
        parallel_tool_calls: Mapping.of(fields.parallel_tool_calls) { |parallel| send("parallel_tool_calls", parallel) },
        top_p: Mapping.of(fields.top_p) { |top_p| send("top_p", top_p) },
        seed: Mapping.of(fields.seed) { |_| Mapping.unsupported("Responses has no seed parameter") },
        stop: Mapping.of_stop(fields.stop) { |_| Mapping.unsupported("Responses has no stop parameter") },
      )
    end

    private def self.chat_reasoning(model : String, spec : Crig::Catalog::ModelSpec?, reasoning : C::Options::Reasoning, azure : Bool = false) : Mapping
      case reasoning.kind
      in .budget?
        Mapping.unsupported("Chat Completions takes an effort level, not a budget")
      in .off?
        if reasons(model) == false
          Mapping.omit("the model does not reason")
        else
          off_refusal(model) || send("reasoning_effort", "none")
        end
      in .effort?
        if reasons(model) == false
          Mapping.unsupported("the model does not reason")
        elsif effort = reasoning.effort
          if azure && effort.max?
            Mapping.unsupported("Azure takes `max` effort only on Responses")
          else
            effort_refusal(model, effort) || send("reasoning_effort", effort.to_wire)
          end
        else
          Mapping.unsupported("the reasoning option names no effort level")
        end
      end
    end

    # How the Responses wire answers `fields` for the OpenAI dialect. Responses
    # has no `seed` and no `stop`.
    def self.responses_options(model : String, fields : C::Options::OptionFields) : OptionMap
      spec = spec(model)
      OptionMap.new(
        reasoning: Mapping.of(fields.reasoning) { |reasoning| responses_reasoning(model, spec, reasoning) },
        cache: Mapping.of(fields.cache) { |cache| cache(model, cache, send_object("prompt_cache_options", {"ttl" => "30m"})) },
        service_tier: Mapping.of(fields.service_tier) { |tier| send("service_tier", tier.to_wire) },
        verbosity: Mapping.of(fields.verbosity) { |verbosity| verbosity(model, verbosity, ->(value : C::Options::Verbosity) { send_object("text", {"verbosity" => value.to_wire}) }) },
        parallel_tool_calls: Mapping.of(fields.parallel_tool_calls) { |parallel| send("parallel_tool_calls", parallel) },
        top_p: Mapping.of(fields.top_p) { |top_p| top_p(model, top_p, fields.reasoning) },
        seed: Mapping.of(fields.seed) { |_| Mapping.unsupported("Responses has no seed parameter") },
        stop: Mapping.of_stop(fields.stop) { |_| Mapping.unsupported("Responses has no stop parameter") },
      )
    end

    private def self.responses_reasoning(model : String, spec : Crig::Catalog::ModelSpec?, reasoning : C::Options::Reasoning) : Mapping
      case reasoning.kind
      in .budget?
        Mapping.unsupported("Responses takes an effort level, not a budget")
      in .off?
        if reasons(model) == false
          Mapping.omit("the model does not reason")
        elsif spec.nil? && !named_responses_can_disable?(model)
          Mapping.unsupported("this model cannot turn reasoning off")
        else
          off_refusal(model) || reasoning_object("none")
        end
      in .effort?
        if reasons(model) == false
          Mapping.unsupported("the model does not reason")
        elsif effort = reasoning.effort
          effort_refusal(model, effort) || reasoning_object(effort.to_wire)
        else
          Mapping.unsupported("the reasoning option names no effort level")
        end
      end
    end

    # The `stop` list sent under `key`, refused past `limit` sequences.
    private def self.stop_list(stop : Array(String), limit : Int32?, key : String) : Mapping
      if limit && stop.size > limit
        return Mapping.unsupported("at most #{limit} stop sequences are taken")
      end

      send_object(key, stop.map { |sequence| JSON::Any.new(sequence) })
    end

    # `value` sent under `key`.
    private def self.send(key : String, value : String) : Mapping
      send_object(key, value)
    end

    private def self.send(key : String, value : Bool) : Mapping
      send_object(key, value)
    end

    private def self.send(key : String, value : Float64) : Mapping
      send_object(key, value)
    end

    private def self.send(key : String, value : UInt64) : Mapping
      send_object(key, value)
    end

    # `reasoning.effort` (or `reasoning_effort`) as one object.
    private def self.reasoning_object(effort : String) : Mapping
      send_object("reasoning", {"effort" => effort})
    end

    private def self.send_object(key : String, value) : Mapping
      Mapping.send(JSON::Any.new({key => json_value(value)}))
    end

    private def self.json_value(value : String) : JSON::Any
      JSON::Any.new(value)
    end

    private def self.json_value(value : Bool) : JSON::Any
      JSON::Any.new(value)
    end

    private def self.json_value(value : Float64) : JSON::Any
      JSON::Any.new(value)
    end

    private def self.json_value(value : UInt64) : JSON::Any
      JSON::Any.new(value)
    end

    private def self.json_value(value : Int32) : JSON::Any
      JSON::Any.new(value.to_i64)
    end

    private def self.json_value(value : Hash(String, String)) : JSON::Any
      JSON::Any.new(value.transform_values { |entry| JSON::Any.new(entry) })
    end

    private def self.json_value(value : Array(JSON::Any)) : JSON::Any
      JSON::Any.new(value)
    end
  end
end
