module Crig::Providers::Ollama::Wire
  # Read observational facts off native records before normalization.
  module ChatProjection
    PROJECT = ->(payload : Bytes, sink : Crig::Observe::ObservationSink) { project(payload, sink) }

    def self.project(payload : Bytes, sink : Crig::Observe::ObservationSink) : Nil
      record = Crig::JSONUtils.parse_full_width(String.new(payload))
      counts = ChatRecord.usage(record)
      if counts.input_tokens || counts.output_tokens
        sink.emit(Crig::Observe::AdapterEvent.usage(Crig::Observe::AdapterUsage.new(input_tokens: counts.input_tokens,
          output_tokens: counts.output_tokens, total_tokens: counts.total_tokens, cached_input_tokens: counts.cached_input_tokens)))
      end
      reason = Crig::JSONUtils::Lenient.str(record, "done_reason")
      verdict = reason ? Crig::Observe::AdapterVerdict.new(finish_reason: sink.scrub(reason), model: Crig::JSONUtils::Lenient.str(record, "model").try { |model| sink.scrub(model) }) : Crig::Observe::AdapterVerdict.new
      sink.provider(verdict, nil)
      if message = Crig::JSONUtils::Lenient.str(record, "error")
        Crig::Observe::ObservedError.new(message: message).emit(sink)
      end
    rescue JSON::ParseException
      nil
    end
  end
end
