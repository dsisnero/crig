module Crig::Providers::Anthropic::Wire
  # Catalog-driven Claude reasoning and sampling policy from pinned options.rs.
  module ClaudeOptions
    alias O = Crig::Completion::Options
    alias M = O::Mapping

    def self.send(value) : M
      M.send(JSON.parse(value.to_json))
    end

    def self.reasoning(model : String, value : O::Reasoning, max_tokens : Int64?) : M
      spec = Anthropic.claude_spec(model)
      case value.kind
      in .off?
        return M.unsupported("thinking cannot be disabled on this model") if spec && !spec.reasoning.can_disable?
        send({"thinking" => {"type" => spec.try(&.compat.thinking_off) || "disabled"}})
      in .effort? then effort(spec, value.effort || raise Crig::Completion::MessageError.new("reasoning names its effort"))
      in .budget?
        tokens = value.tokens || raise Crig::Completion::MessageError.new("reasoning names its budget")
        return M.unsupported("this model takes an effort level, not a thinking budget") if spec && spec.reasoning.budget.nil?
        return M.unsupported("a thinking budget must be at least 1024 tokens") if tokens < 1024
        return M.unsupported("a thinking budget must be below `max_tokens`") if max_tokens && tokens >= max_tokens
        send({"thinking" => {"type" => "enabled", "budget_tokens" => tokens}})
      end
    end

    private def self.effort(spec : Crig::Catalog::ModelSpec?, effort : O::Effort) : M
      return M.unsupported("Claude has no `minimal` effort level") if effort.minimal?
      if spec
        return M.unsupported("this model takes a thinking budget, not an effort level") if spec.reasoning.levels.empty?
        return M.unsupported("this model has no `#{effort.to_wire}` effort level") unless spec.reasoning.levels.includes?(effort)
        return send({"output_config" => {"effort" => effort.to_wire}}) unless spec.compat.adaptive_thinking?
      end
      send({"thinking" => {"type" => "adaptive"}, "output_config" => {"effort" => effort.to_wire}})
    end

    def self.top_p(model : String, value : Float64, temperature : Bool) : M
      return M.unsupported("this model does not take `top_p`") if Anthropic.claude_spec(model).try(&.sampling.try(&.never?))
      return M.unsupported("this model takes `temperature` or `top_p`, not both") if temperature
      send({"top_p" => value})
    end

    def self.cache(wire : Messages, value : O::CacheRetention) : M
      case value
      in .none?
        return M.unsupported("the wire places cache markers (`with_prompt_caching` or `with_static_prefix_cache_ttl`)") if wire.prompt_caching? || wire.static_prefix_cache_ttl
        M.omit("no cache marker is sent")
      in .short? then send({"cache_control" => {"type" => "ephemeral"}})
      in .long?  then send({"cache_control" => {"type" => "ephemeral", "ttl" => "1h"}})
      end
    end

    def self.tier(value : O::ServiceTier) : M
      case value
      in .auto?     then send({"service_tier" => "auto"})
      in .default?  then send({"service_tier" => "standard_only"})
      in .priority? then M.unsupported("Anthropic has no priority-only tier; `auto` uses Priority capacity under a commitment")
      in .flex?     then M.unsupported("Anthropic has no flex tier")
      end
    end
  end
end
