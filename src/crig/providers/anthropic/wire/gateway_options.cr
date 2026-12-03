module Crig::Providers::Anthropic::Wire
  # Verified option cells for Messages-format gateways; unknown cells refuse.
  module GatewayOptions
    alias O = Crig::Completion::Options
    alias M = O::Mapping

    def self.minimax(model : String, fields : O::OptionFields) : O::OptionMap
      O::OptionMap.new(
        reasoning: M.of(fields.reasoning) { |value| minimax_reasoning(model, value) },
        cache: M.of(fields.cache) { |value| minimax_cache(value) },
        service_tier: M.of(fields.service_tier) { |value| minimax_tier(value) },
        verbosity: M.of(fields.verbosity) { M.unsupported("MiniMax has no verbosity setting") },
        parallel_tool_calls: M.of(fields.parallel_tool_calls) { |value| value ? M.omit("parallel tool use is the default") : M.unsupported("unverified for minimax") },
        top_p: M.of(fields.top_p) { |value| ClaudeOptions.send({"top_p" => value}) },
        seed: M.of(fields.seed) { M.unsupported("MiniMax has no seed parameter") },
        stop: M.of_stop(fields.stop) { M.unsupported("MiniMax documents `stop_sequences` as ignored") },
      )
    end

    private def self.minimax_reasoning(model : String, value : O::Reasoning) : M
      model = model.downcase
      flash = model.starts_with?("minimax-m3.1")
      m3 = !flash && model.starts_with?("minimax-m3")
      case value.kind
      in .off?    then m3 ? ClaudeOptions.send({"thinking" => {"type" => "disabled"}}) : M.unsupported("thinking cannot be disabled on this model")
      in .budget? then M.unsupported("unverified for minimax")
      in .effort?
        effort = value.effort || raise Crig::Completion::MessageError.new("reasoning names its effort")
        return M.unsupported("MiniMax has no `minimal` effort level") if effort.minimal?
        flash ? ClaudeOptions.send({"output_config" => {"effort" => effort.to_wire}}) : M.unsupported("this model takes no effort level")
      end
    end

    private def self.minimax_cache(value : O::CacheRetention) : M
      case value
      in .none?  then M.omit("passive caching cannot be turned off; no marker is sent")
      in .short? then M.place
      in .long?  then M.unsupported("MiniMax caches for five minutes only")
      end
    end

    private def self.minimax_tier(value : O::ServiceTier) : M
      case value
      in .default?      then ClaudeOptions.send({"service_tier" => "standard"})
      in .priority?     then ClaudeOptions.send({"service_tier" => "priority"})
      in .auto?, .flex? then M.unsupported("MiniMax takes only the standard and priority tiers")
      end
    end

    def self.xiaomi(request : Crig::Completion::Request::CompletionRequest, fields : O::OptionFields) : O::OptionMap
      O::OptionMap.new(
        reasoning: M.of(fields.reasoning) { |value| value.kind.off? ? ClaudeOptions.send({"thinking" => {"type" => "disabled"}}) : M.unsupported("MiMo takes only thinking enabled or disabled") },
        cache: M.of(fields.cache) { |value| cache(value) },
        service_tier: M.of(fields.service_tier) { M.unsupported("unverified for xiaomimimo") },
        verbosity: M.of(fields.verbosity) { M.unsupported("unverified for xiaomimimo") },
        parallel_tool_calls: M.of(fields.parallel_tool_calls) { |value| MessagesOptions.parallel(request, value) },
        top_p: M.of(fields.top_p) { |value| (0.01..1.0).includes?(value) ? ClaudeOptions.send({"top_p" => value}) : M.unsupported("MiMo takes `top_p` from 0.01 to 1.0") },
        seed: M.of(fields.seed) { M.unsupported("unverified for xiaomimimo") },
        stop: M.of_stop(fields.stop) { |value| ClaudeOptions.send({"stop_sequences" => value}) },
      )
    end

    def self.cache(value : O::CacheRetention) : M
      case value
      in .none?  then M.omit("caching is implicit and cannot be turned off; no marker is sent")
      in .short? then M.omit("caching is implicit")
      in .long?  then M.unsupported("the provider has no retention control")
      end
    end

    def self.implicit(fields : O::OptionFields) : O::OptionMap
      reason = "unverified for this Messages-format provider"
      O::OptionMap.new(
        reasoning: M.of(fields.reasoning) { M.unsupported(reason) },
        cache: M.of(fields.cache) { |value| cache(value) },
        service_tier: M.of(fields.service_tier) { M.unsupported(reason) },
        verbosity: M.of(fields.verbosity) { M.unsupported(reason) },
        parallel_tool_calls: M.of(fields.parallel_tool_calls) { |value| value ? M.omit("parallel tool use is the default") : M.unsupported(reason) },
        top_p: M.of(fields.top_p) { M.unsupported(reason) },
        seed: M.of(fields.seed) { M.unsupported(reason) },
        stop: M.of_stop(fields.stop) { M.unsupported(reason) },
      )
    end
  end
end
