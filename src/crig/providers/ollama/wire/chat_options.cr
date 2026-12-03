module Crig::Providers::Ollama::Wire
  # Portable generation options, mapped separately for the two daemon APIs.
  module ChatOptions
    alias O = Crig::Completion::Options
    alias M = O::Mapping

    def self.send(key : String, value, native = false) : M
      fields = JSON.parse({key => value}.to_json)
      M.send(native ? JSON::Any.new({"options" => fields}) : fields)
    end

    def self.reasoning(value : O::Reasoning, native : Bool) : M
      if value.kind.budget?
        return M.unsupported(native ? "Ollama takes a thinking level, not a budget" : "Ollama takes an effort level, not a budget")
      end
      return native ? send("think", false) : send("reasoning_effort", "none") if value.kind.off?
      effort = value.effort || raise Crig::Completion::MessageError.new("reasoning effort names a level")
      if native && !{O::Effort::Low, O::Effort::Medium, O::Effort::High, O::Effort::Max}.includes?(effort)
        return M.unsupported("Ollama has no `#{effort.to_wire}` thinking level")
      end
      send(native ? "think" : "reasoning_effort", effort.to_wire)
    end

    def self.cache(value : O::CacheRetention, native : Bool) : M
      if native
        return value.none? ? M.omit("Ollama keeps no prompt cache to stop") : M.unsupported("Ollama has no prompt cache retention; `keep_alive` keeps the model loaded")
      end
      value.short? ? M.omit("Ollama reuses the loaded prompt") : M.unsupported("Ollama's OpenAI-compatible API does not support it")
    end

    def self.map(fields : O::OptionFields, native = true) : O::OptionMap
      refused = native ? "Ollama's `/api/chat` has no such field" : "Ollama's OpenAI-compatible API does not support it"
      O::OptionMap.new(
        reasoning: M.of(fields.reasoning) { |value| reasoning(value, native) },
        cache: M.of(fields.cache) { |value| cache(value, native) },
        service_tier: M.of(fields.service_tier) { M.unsupported(refused) },
        verbosity: M.of(fields.verbosity) { M.unsupported(refused) },
        parallel_tool_calls: M.of(fields.parallel_tool_calls) { M.unsupported(refused) },
        top_p: M.of(fields.top_p) { |value| send("top_p", value, native) },
        seed: M.of(fields.seed) { |value| send("seed", value, native) },
        stop: M.of_stop(fields.stop) { |value| send("stop", value, native) },
      )
    end
  end
end
