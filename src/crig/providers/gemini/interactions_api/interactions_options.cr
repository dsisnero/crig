require "../wire/generation_thinking"

module Crig::Providers::Gemini::Interactions
  # The Interactions spelling and supported cells differ from GenerateContent.
  module InteractionsOptions
    alias O = Crig::Completion::Options
    alias M = O::Mapping

    def self.config(value) : M
      M.send(JSON.parse({"generation_config" => value}.to_json))
    end

    def self.map(model : String, fields : O::OptionFields) : O::OptionMap
      O::OptionMap.new(
        reasoning: M.of(fields.reasoning) { |value| reasoning(model, value) },
        cache: M.of(fields.cache) { |value| value.short? ? M.omit("Gemini caches prompts implicitly") : M.unsupported("the Interactions API has no cache control") },
        service_tier: M.of(fields.service_tier) { |value| value.auto? ? M.omit("the standard tier is the default") : M.send(JSON.parse({"service_tier" => value.default? ? "standard" : value.to_wire}.to_json)) },
        verbosity: M.of(fields.verbosity) { M.unsupported("the Interactions API has no such field") },
        parallel_tool_calls: M.of(fields.parallel_tool_calls) { |value| value ? M.omit("parallel function calls are the default") : M.unsupported("the Interactions API has no such field") },
        top_p: M.of(fields.top_p) { M.unsupported("unverified for the Interactions API, which no longer lists it") },
        seed: M.of(fields.seed) { |value| value <= Int32::MAX ? config({"seed" => value.to_i32}) : M.unsupported("Gemini's seed is a 32-bit integer") },
        stop: M.of_stop(fields.stop) { |value| value.size <= 5 ? config({"stop_sequences" => value}) : M.unsupported("Gemini takes at most 5 stop sequences") },
      )
    end

    private def self.reasoning(model : String, value : O::Reasoning) : M
      return M.unsupported("the Interactions API takes a thinking level: no budget, no off") unless value.kind.effort?
      effort = value.effort || raise Crig::Completion::MessageError.new("reasoning names its effort")
      return M.unsupported("Gemini's thinking levels stop at `high`") if effort.x_high? || effort.max?
      thinking = Gemini::Wire::GenerationThinking.of(model)
      if levels = thinking.levels
        return M.unsupported("this model has no `#{effort.to_wire}` thinking level") unless levels.includes?(effort)
      elsif thinking.budget || thinking.absent?
        return M.unsupported("this model takes no thinking level")
      end
      config({"thinking_level" => effort.to_wire})
    end
  end
end
