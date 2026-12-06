module Crig::Providers::Cohere::Wire
  # Observation reads reported metadata before normalization.
  module ChatProjection
    PROJECT = ->(payload : Bytes, sink : Crig::Observe::ObservationSink) { project(payload, sink) }

    def self.project(payload : Bytes, sink : Crig::Observe::ObservationSink) : Nil
      fields = Crig::JSONUtils.parse_full_width(String.new(payload))
      ending = fields["delta"]? || fields
      if usage = ending["usage"]?
        counts = ChatFields.usage(usage)
        sink.emit(Crig::Observe::AdapterEvent.usage(Crig::Observe::AdapterUsage.new(
          input_tokens: counts.input_tokens, output_tokens: counts.output_tokens, total_tokens: counts.total_tokens,
          cached_input_tokens: counts.cached_input_tokens, reasoning_tokens: counts.reasoning_tokens)))
      end
      reason = Crig::JSONUtils::Lenient.str(ending, "finish_reason").try { |text| sink.scrub(text) }
      id = Crig::JSONUtils::Lenient.str(fields, "id").try { |text| sink.scrub(text) }
      sink.provider(Crig::Observe::AdapterVerdict.new(finish_reason: reason), id)
    rescue JSON::ParseException
      nil
    end
  end
end
