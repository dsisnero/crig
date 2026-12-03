require "./claude_options"
require "./gateway_options"

module Crig::Providers::Anthropic::Wire
  # Each Messages-format dialect answers every portable option independently.
  module MessagesOptions
    alias C = Crig::Completion
    alias O = C::Options
    alias M = O::Mapping

    def self.parallel(request : C::Request::CompletionRequest, value : Bool) : M
      return M.omit("parallel tool use is the default") if value
      return M.omit("the request declares no tools to call in parallel") unless C::History.declares_tools?(request)
      choice = request.tool_choice
      return M.omit("the request calls no tools") if choice.try(&.kind.none?)
      fields = {"disable_parallel_tool_use" => JSON::Any.new(true)}
      fields["type"] = JSON::Any.new("auto") if choice.nil? || choice.kind.auto?
      M.send(JSON::Any.new({"tool_choice" => JSON::Any.new(fields)}))
    end

    def self.map(wire : Messages, request : C::Request::CompletionRequest, fields : O::OptionFields) : O::OptionMap
      case wire.provider.dialect.name
      when Dialects::ANTHROPIC.name                    then anthropic(wire, request, fields)
      when Dialects::MINIMAX.name                      then GatewayOptions.minimax(request.model || wire.model, fields)
      when Dialects::XIAOMIMIMO.name                   then GatewayOptions.xiaomi(request, fields)
      when Dialects::ZAI.name, Dialects::MOONSHOT.name then GatewayOptions.implicit(fields)
      else                                                  unknown(fields)
      end
    end

    private def self.unknown(fields : O::OptionFields) : O::OptionMap
      reason = "no option mapping is known for this Messages-format provider"
      O::OptionMap.new(reasoning: M.of(fields.reasoning) { M.unsupported(reason) },
        cache: M.of(fields.cache) { M.unsupported(reason) }, service_tier: M.of(fields.service_tier) { M.unsupported(reason) },
        verbosity: M.of(fields.verbosity) { M.unsupported(reason) }, parallel_tool_calls: M.of(fields.parallel_tool_calls) { M.unsupported(reason) },
        top_p: M.of(fields.top_p) { M.unsupported(reason) }, seed: M.of(fields.seed) { M.unsupported(reason) }, stop: M.of_stop(fields.stop) { M.unsupported(reason) })
    end

    private def self.anthropic(wire : Messages, request : C::Request::CompletionRequest, fields : O::OptionFields) : O::OptionMap
      model = request.model || wire.model
      tokens = request.max_tokens || (model == wire.model ? wire.default_max_tokens : wire.provider.dialect.default_max_tokens(model)).try(&.to_i64)
      O::OptionMap.new(
        reasoning: M.of(fields.reasoning) { |value| ClaudeOptions.reasoning(model, value, tokens) },
        cache: M.of(fields.cache) { |value| ClaudeOptions.cache(wire, value) },
        service_tier: M.of(fields.service_tier) { |value| ClaudeOptions.tier(value) },
        verbosity: M.of(fields.verbosity) { M.unsupported("Anthropic has no verbosity setting") },
        parallel_tool_calls: M.of(fields.parallel_tool_calls) { |value| parallel(request, value) },
        top_p: M.of(fields.top_p) { |value| ClaudeOptions.top_p(model, value, !request.temperature.nil?) },
        seed: M.of(fields.seed) { M.unsupported("Anthropic has no seed parameter") },
        stop: M.of_stop(fields.stop) { |value| ClaudeOptions.send({"stop_sequences" => value}) },
      )
    end
  end
end
