require "../wire/generate_content_fields"

module Crig::Providers::Gemini::Interactions
  # Lenient wire facts: every count is read through the shared unsigned reader,
  # so an interaction's widest counter keeps its value.
  module InteractionsFields
    alias N = Gemini::Wire::GenerateContentFields

    def self.usage(value : JSON::Any?) : Crig::Completion::Usage
      tools = count(value, "total_tool_use_tokens")
      thoughts = count(value, "total_thought_tokens")
      input = count(value, "total_input_tokens").try { |base| add(base, tools || 0_u64) }
      output = count(value, "total_output_tokens").try { |base| add(base, thoughts || 0_u64) }
      total = input && output ? add(input, output) : nil
      Crig::Completion::Usage.new(input_tokens: input, output_tokens: output, total_tokens: total,
        cached_input_tokens: count(value, "total_cached_tokens"), reasoning_tokens: thoughts, tool_use_prompt_tokens: tools)
    end

    private def self.count(value : JSON::Any?, key : String) : UInt64?
      N.offset(value, key)
    end

    private def self.add(left : UInt64, right : UInt64) : UInt64
      Crig::Completion::Usage.saturated(left, right)
    end

    def self.ending(status : String?, errors : Array(JSON::Any)) : {Crig::Completion::FinishReason?, String?}
      messages = errors.compact_map { |error| N.str(error, "message") }
      detail = messages.empty? ? "" : ": #{messages.join("; ")}"
      error = case status
              when "failed", "cancelled"   then "The interaction #{status}#{detail}"
              when "in_progress", "queued" then "The interaction was read while #{status}"
              when nil                     then "The interaction states no status"
              end
      reason = case status
               when "completed"                     then Crig::Completion::FinishReason.from_wire("stop")
               when "requires_action"               then Crig::Completion::FinishReason.from_wire("tool_calls")
               when "incomplete", "budget_exceeded" then Crig::Completion::FinishReason.from_wire("length")
               else                                      status.try { |name| Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Other, name) }
               end
      {reason, error}
    end
  end
end
