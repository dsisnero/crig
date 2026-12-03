module Crig::Providers::Ollama::Wire
  # A native record exactly as sent; optional facts are read leniently.
  struct ChatRecord
    getter fields : JSON::Any

    def initialize(@fields : JSON::Any)
    end

    def self.str(value : JSON::Any?, key : String) : String?
      value.try(&.as_h?).try(&.[key]?).try(&.as_s?)
    end

    def self.count(value : JSON::Any, key : String) : Int64?
      held = value.as_h?.try(&.[key]?) || return
      if text = held.as_s?
        return text.strip.to_u64?.try(&.clamp(0_u64, Int64::MAX.to_u64).to_i64)
      end
      return held.as_i64?.try { |count| count >= 0 ? count : nil } if held.as_i64?
      number = held.as_f?
      return unless number && number.finite? && number >= 0 && number.trunc == number
      number >= Int64::MAX.to_f64 ? Int64::MAX : number.to_i64
    end

    def self.usage(record : JSON::Any) : Crig::Completion::Usage
      input = count(record, "prompt_eval_count")
      output = count(record, "eval_count")
      total = input && output ? (input.to_i128 + output).clamp(0_i128, Int64::MAX.to_i128).to_i64 : nil
      Crig::Completion::Usage.new(input_tokens: input, output_tokens: output, total_tokens: total,
        cached_input_tokens: count(record, "prompt_eval_cached_count"))
    end
  end
end
