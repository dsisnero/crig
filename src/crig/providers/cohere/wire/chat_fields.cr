module Crig::Providers::Cohere::Wire
  # Lenient native usage projection, shared with observation. Field reads are
  # the shared `JSONUtils::Lenient` vocabulary.
  module ChatFields
    def self.count(value : JSON::Any?, pointer : String) : UInt64?
      Crig::JSONUtils::Lenient.as_u64_lenient(Crig::JSONUtils::Lenient.at(value, "/#{pointer}"))
    end

    def self.usage(value : JSON::Any?) : Crig::Completion::Usage
      input = count(value, "tokens/input_tokens") || count(value, "billed_units/input_tokens")
      output = count(value, "tokens/output_tokens") || count(value, "billed_units/output_tokens")
      total = input && output ? Crig::Completion::Usage.saturated(input, output) : nil
      Crig::Completion::Usage.new(input_tokens: input, output_tokens: output, total_tokens: total,
        cached_input_tokens: count(value, "cached_tokens"), reasoning_tokens: count(value, "tokens/reasoning_tokens"))
    end

    def self.billed(value : JSON::Any?) : Crig::Completion::Usage?
      input = count(value, "billed_units/input_tokens") || return
      output = count(value, "billed_units/output_tokens") || return
      Crig::Completion::Usage.new(input_tokens: input, output_tokens: output)
    end

    def self.finish(reason : String) : Crig::Completion::FinishReason
      case reason
      when "COMPLETE", "STOP_SEQUENCE" then Crig::Completion::FinishReason.from_wire("stop")
      when "MAX_TOKENS"                then Crig::Completion::FinishReason.from_wire("length")
      when "TOOL_CALL"                 then Crig::Completion::FinishReason.from_wire("tool_calls")
      else                                  Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Other, reason)
      end
    end
  end
end
