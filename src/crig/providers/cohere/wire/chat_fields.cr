module Crig::Providers::Cohere::Wire
  # Lenient native field/usage projection, shared with observation.
  module ChatFields
    def self.str(value : JSON::Any?, key : String) : String?
      value.try(&.as_h?).try(&.[key]?).try(&.as_s?)
    end

    def self.array(value : JSON::Any?, key : String) : Array(JSON::Any)
      value.try(&.as_h?).try(&.[key]?).try(&.as_a?) || [] of JSON::Any
    end

    def self.offset(value : JSON::Any?, key : String) : UInt64?
      held = value.try(&.as_h?).try(&.[key]?) || return
      return held.as_s?.try(&.strip.to_u64?) if held.as_s?
      integer = held.as_i64?
      return integer >= 0 ? integer.to_u64 : nil if integer
      number = held.as_f?
      return unless number && number.finite? && number >= 0 && number.trunc == number
      number >= UInt64::MAX.to_f64 ? UInt64::MAX : number.to_u64
    end

    def self.count(value : JSON::Any?, pointer : String) : UInt64?
      parts = pointer.split('/')
      held = value
      parts.each { |key| held = held.try(&.as_h?).try(&.[key]?) }
      offset(JSON::Any.new({"value" => (held || JSON::Any.new(nil))}), "value")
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
