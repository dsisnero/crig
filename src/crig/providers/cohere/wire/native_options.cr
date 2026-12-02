module Crig::Providers::Cohere::Wire
  # Cohere's portable generation-option answers, for both pinned routes.
  module NativeOptions
    alias O = Crig::Completion::Options
    alias M = O::Mapping

    def self.send(key : String, value) : M
      M.send(JSON.parse({key => value}.to_json))
    end

    def self.reasoning(model : String, reasoning : O::Reasoning, native : Bool) : M
      thinks = Crig::Catalog::Catalog.lookup("cohere", model).try(&.reasoning.supported?)
      return compatibility_reasoning(reasoning, thinks) unless native
      if reasoning.kind.off?
        reasons = thinks.nil? ? model.includes?("reasoning") : thinks
        return reasons ? send("thinking", {"type" => "disabled"}) : M.omit("the model does not think")
      end
      return M.unsupported("the model does not think") if thinks == false
      if reasoning.kind.effort?
        effort = reasoning.effort || raise Crig::Completion::MessageError.new("a reasoning effort names its level")
        return send("thinking", {"type" => "enabled"}) if effort.high?
        return M.unsupported("Cohere takes thinking on or a token budget, not `#{effort.to_wire}`")
      end
      send("thinking", {"type" => "enabled", "token_budget" => reasoning.tokens})
    end

    private def self.compatibility_reasoning(reasoning : O::Reasoning, thinks : Bool?) : M
      case reasoning.kind
      in .off?    then send("reasoning_effort", "none")
      in .budget? then M.unsupported("the Compatibility API takes no thinking budget")
      in .effort?
        return M.unsupported("the Compatibility API takes only `none` and `high`") unless reasoning.effort == O::Effort::High
        thinks == false ? M.unsupported("the model does not think") : send("reasoning_effort", "high")
      end
    end

    def self.map(model : String, request : Crig::Completion::Request::CompletionRequest, fields : O::OptionFields, native = true) : O::OptionMap
      model = request.model || model
      unsupported = native ? "Cohere's chat API has no such field" : "Cohere's Compatibility API does not support it"
      O::OptionMap.new(
        reasoning: M.of(fields.reasoning) { |value| reasoning(model, value, native) },
        cache: M.of(fields.cache) { |value| native_cache(value, native) },
        service_tier: M.of(fields.service_tier) { M.unsupported(native ? "Cohere's `priority` is a queue position, not a tier" : unsupported) },
        verbosity: M.of(fields.verbosity) { M.unsupported(unsupported) },
        parallel_tool_calls: M.of(fields.parallel_tool_calls) { M.unsupported(unsupported) },
        top_p: M.of(fields.top_p) { |value| !native || (0.01..0.99).includes?(value) ? send(native ? "p" : "top_p", value) : M.unsupported("Cohere takes `p` from 0.01 to 0.99") },
        seed: M.of(fields.seed) { |value| send("seed", value) },
        stop: M.of_stop(fields.stop) { |value| !native || value.size <= 5 ? send(native ? "stop_sequences" : "stop", value) : M.unsupported("Cohere takes at most 5 stop sequences") },
      )
    end

    private def self.native_cache(value : O::CacheRetention, native : Bool) : M
      return M.unsupported("the Compatibility API has no cache control") unless native
      value.none? ? M.omit("Cohere does not cache prompts") : M.unsupported("Cohere has no prompt cache")
    end
  end
end
