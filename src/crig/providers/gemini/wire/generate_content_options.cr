require "./generation_route"
require "./generation_thinking"

module Crig::Providers::Gemini::Wire
  # Pinned GenerateContent mappings; raw fields still merge last in FinalBody.
  module GenerateContentOptions
    alias O = Crig::Completion::Options
    alias M = O::Mapping

    def self.config(value) : M
      M.send(JSON.parse({"generationConfig" => value}.to_json))
    end

    def self.map(model : String, route : GenerationRoute, fields : O::OptionFields) : O::OptionMap
      thinking = GenerationThinking.of(model)
      O::OptionMap.new(
        reasoning: M.of(fields.reasoning) { |value| reasoning(thinking, route, value) },
        cache: M.of(fields.cache) { |value| cache(value) },
        service_tier: M.of(fields.service_tier) { |value| tier(route, value) },
        verbosity: M.of(fields.verbosity) { M.unsupported("Gemini has no verbosity setting") },
        parallel_tool_calls: M.of(fields.parallel_tool_calls) { |value| value ? M.omit("parallel function calls are the default") : M.unsupported("Gemini cannot turn parallel function calls off") },
        top_p: M.of(fields.top_p) { |value| config({"topP" => value}) },
        seed: M.of(fields.seed) { |value| value <= Int32::MAX ? config({"seed" => value.to_i32}) : M.unsupported("Gemini's seed is a 32-bit integer") },
        stop: M.of_stop(fields.stop) { |value| value.size <= 5 ? config({"stopSequences" => value}) : M.unsupported("Gemini takes at most 5 stop sequences") },
      )
    end

    private def self.reasoning(thinking : GenerationThinking, route : GenerationRoute, value : O::Reasoning) : M
      case value.kind
      in .off?    then off(thinking)
      in .effort? then effort(thinking, route, value.effort || raise Crig::Completion::MessageError.new("reasoning names its effort"))
      in .budget? then budget(thinking, value.tokens || raise Crig::Completion::MessageError.new("reasoning names its budget"))
      end
    end

    private def self.off(thinking : GenerationThinking) : M
      if thinking.can_disable?
        thinking.budget ? config({"thinkingConfig" => {"thinkingBudget" => 0}}) : config({"thinkingConfig" => {"thinkingLevel" => "minimal"}})
      elsif thinking.absent?
        M.omit("the model does not think")
      else
        M.unsupported("this model cannot turn thinking off")
      end
    end

    private def self.effort(thinking : GenerationThinking, route : GenerationRoute, effort : O::Effort) : M
      return M.unsupported("Gemini's thinking levels stop at `high`") if effort.x_high? || effort.max?
      return M.unsupported("unverified for gemini-grpc: Google's proto has no thinking level") if route.grpc?
      if levels = thinking.levels
        return M.unsupported("this model has no `#{effort.to_wire}` thinking level") unless levels.includes?(effort)
      elsif thinking.budget
        return M.unsupported("Gemini 2.5 takes a thinking budget, and rig has no effort-to-budget table")
      elsif thinking.absent?
        return M.unsupported("the model does not think")
      end
      config({"thinkingConfig" => {"thinkingLevel" => effort.to_wire}})
    end

    private def self.budget(thinking : GenerationThinking, tokens : Int32) : M
      if budget = thinking.budget
        return M.unsupported("this model takes a thinking budget from #{budget.begin} to #{budget.end}") unless budget.includes?(tokens)
      elsif thinking.levels
        return M.unsupported("this model takes a thinking level, not a budget")
      elsif thinking.absent?
        return M.unsupported("the model does not think")
      end
      config({"thinkingConfig" => {"thinkingBudget" => tokens}})
    end

    private def self.cache(value : O::CacheRetention) : M
      case value
      in .short? then M.omit("Gemini caches prompts implicitly")
      in .none?  then M.unsupported("implicit caching cannot be turned off per request")
      in .long?  then M.unsupported("explicit caching is a `cachedContents` resource, not a request field")
      end
    end

    private def self.tier(route : GenerationRoute, value : O::ServiceTier) : M
      return M.omit("the standard tier is the default") if value.auto?
      return M.unsupported("the gRPC request has no service tier") if route.grpc?
      if route.vertex?
        return value.default? ? M.omit("Vertex AI serves standard pay-as-you-go by default") : M.unsupported("Vertex AI selects this tier by request headers its SDK transport cannot set")
      end
      M.send(JSON.parse({"serviceTier" => value.default? ? "standard" : value.to_wire}.to_json))
    end
  end
end
