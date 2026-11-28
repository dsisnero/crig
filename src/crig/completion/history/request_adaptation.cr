module Crig::Completion::Request
  struct CompletionRequest
    # The target-aware replacement for the issuer-only compatibility door.
    # Returns a new request; callers preparing a request must use this value.
    def replayable_to(target : Crig::Completion::History::ReplayTarget) : self
      target = target.route(self) || target
      model = @model || target.model
      stored = target.continues_stored?(self)
      context = if target.binds_context?(model) && !target.drops_unbound_items?(self)
                  Crig::Completion::History.context_of(self, target, model)
                end
      inputs = Crig::Completion::History::Request.new(model, stored, stored || target.declares_tools?(self), context)
      history = target.takes_documents? ? @chat_history : chat_history_with_documents
      adapted = Crig::Completion::History.adapt_for(history, target, inputs)
      self.class.new(
        adapted, @model, @preamble,
        target.takes_documents? ? @documents : [] of Document,
        @tools, @provider_tools, @temperature, @max_tokens, @tool_choice,
        @additional_params, @output_schema, @record_telemetry_content, @options, @provider_options, @accept_unknown_finish_reasons,
      )
    end
  end
end
