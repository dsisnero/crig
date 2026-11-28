module Crig::Completion
  # Reuse the one option merge to expose the resolved request to replay.
  module Preparation
    def self.resolve(request : Request::CompletionRequest, model : String?) : Request::CompletionRequest
      params = request.additional_params
      raw = params.try(&.as_h?)
      unless request.provider_tools.empty? || raw.try(&.has_key?("tools"))
        params = Request.provider_tools_in_params(params, request.provider_tools)
      end
      history = request.chat_history
      if preamble = request.preamble.presence
        history = [Message.system(preamble)] + history unless history.first?.try(&.rag_text) == preamble && history.first?.try(&.role.system?)
      end
      copy(request, model, history, params)
    end

    def self.overlay(request : Request::CompletionRequest, target : History::ReplayTarget) : Request::CompletionRequest
      sends = target.map_options(request, request.options.fields).slots.compact_map { |(_, mapping)| mapping.sent_value.try(&.as_h?) }
      provider = Options::Merge.provider_layer(target, request)
      upper = Options::Merge.upper_layers(sends, provider.fields, Options::Merge.raw_layer(request))
      copy(request, request.model, request.chat_history, upper.empty? ? nil : JSON::Any.new(upper))
    end

    private def self.copy(request : Request::CompletionRequest, model : String?, history : Array(Message), params : JSON::Any?) : Request::CompletionRequest
      Request::CompletionRequest.new(
        history, model, nil, request.documents, request.tools, [] of Request::ProviderToolDefinition,
        request.temperature, request.max_tokens, request.tool_choice, params,
        request.output_schema, request.record_telemetry_content, request.options,
        request.provider_options, request.accept_unknown_finish_reasons?,
      )
    end
  end
end
