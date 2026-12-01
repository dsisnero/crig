module Crig::Providers::Gemini::Wire
  # Lenient field projection for the native decoder and its citations.
  module GenerateContentFields
    def self.value(item : JSON::Any?, key : String) : JSON::Any?
      item.try(&.as_h?).try(&.[key]?)
    end

    def self.str(item : JSON::Any?, key : String) : String?
      value(item, key).try(&.as_s?)
    end

    def self.array(item : JSON::Any?, key : String) : Array(JSON::Any)
      value(item, key).try(&.as_a?) || [] of JSON::Any
    end

    def self.number(item : JSON::Any?, key : String) : UInt64?
      value(item, key).try(&.as_i64?).try { |count| count >= 0 ? count.to_u64 : nil }
    end

    # Lenient::u64 accepts numeric strings and integral floats for positions
    # and observation facts; normalized usage deliberately uses strict counts.
    def self.offset(item : JSON::Any?, key : String) : UInt64?
      value = value(item, key) || return
      if text = value.as_s?
        return text.strip.to_u64?
      end
      if (integer = value.as_i64?) && integer >= 0
        return integer.to_u64
      end
      if float = value.as_f?
        return unless float.finite? && float >= 0 && float.trunc == float
        return float >= UInt64::MAX.to_f64 ? UInt64::MAX : float.to_u64
      end
      nil
    end

    def self.finish(reason : String) : Crig::Completion::FinishReason
      kind = case reason
             when "STOP"                                                                                                         then "stop"
             when "MAX_TOKENS"                                                                                                   then "length"
             when "SAFETY", "BLOCKLIST", "PROHIBITED_CONTENT", "SPII", "IMAGE_SAFETY", "IMAGE_PROHIBITED_CONTENT", "MODEL_ARMOR" then "content_filter"
             else                                                                                                                     return Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Other, reason)
             end
      Crig::Completion::FinishReason.from_wire(kind)
    end

    private def self.count(item : JSON::Any?, key : String) : Int64?
      number(item, key).try(&.to_i64)
    end

    private def self.sum(left : Int64, right : Int64) : Int64
      (left.to_i128 + right).clamp(0_i128, Int64::MAX.to_i128).to_i64
    end

    def self.usage(item : JSON::Any?) : Crig::Completion::Usage
      return Crig::Completion::Usage.new unless item
      tools = count(item, "toolUsePromptTokenCount")
      thoughts = count(item, "thoughtsTokenCount")
      input = sum(count(item, "promptTokenCount") || 0_i64, tools || 0_i64)
      output = sum(count(item, "candidatesTokenCount") || 0_i64, thoughts || 0_i64)
      Crig::Completion::Usage.new(input_tokens: input, output_tokens: output, total_tokens: sum(input, output),
        cached_input_tokens: count(item, "cachedContentTokenCount"), reasoning_tokens: thoughts, tool_use_prompt_tokens: tools)
    end

    def self.blocked(feedback : JSON::Any?) : Crig::ProviderError?
      reason = value(feedback, "blockReason") || return
      name = reason.as_s? || (reason.as_i64? || reason.as_f?).try { |number| "BLOCK_REASON_#{number}" } || return
      return if {"BLOCK_REASON_UNSPECIFIED", "BLOCKED_REASON_UNSPECIFIED"}.includes?(name)
      ratings = array(feedback, "safetyRatings").map do |rating|
        category = value(rating, "category")
        probability = value(rating, "probability")
        "#{category.try(&.as_s?) || category.try(&.to_json) || "<unset>"}=#{probability.try(&.as_s?) || probability.try(&.to_json) || "<unset>"}"
      end
      suffix = ratings.empty? ? "" : ", safety_ratings=[#{ratings.join(", ")}]"
      error = Crig::ProviderResponseError.without_status("Gemini blocked the prompt: block_reason=#{name}#{suffix}").with_code(name)
      refusal = {"SAFETY", "BLOCKLIST", "PROHIBITED_CONTENT", "IMAGE_SAFETY", "MODEL_ARMOR", "JAILBREAK"}.includes?(name)
      Crig::ProviderError.preserved(refusal ? error.with_refusal(true) : error.with_transient(true))
    end
  end
end
