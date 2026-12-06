module Crig::Providers::Ollama::Wire
  # A native record exactly as sent; optional facts are read through the shared
  # `JSONUtils::Lenient` vocabulary.
  struct ChatRecord
    getter fields : JSON::Any

    def initialize(@fields : JSON::Any)
    end

    def self.usage(record : JSON::Any) : Crig::Completion::Usage
      input = Crig::JSONUtils::Lenient.u64(record, "prompt_eval_count")
      output = Crig::JSONUtils::Lenient.u64(record, "eval_count")
      total = input && output ? Crig::Completion::Usage.saturated(input, output) : nil
      Crig::Completion::Usage.new(input_tokens: input, output_tokens: output, total_tokens: total,
        cached_input_tokens: Crig::JSONUtils::Lenient.u64(record, "prompt_eval_cached_count"))
    end
  end
end
