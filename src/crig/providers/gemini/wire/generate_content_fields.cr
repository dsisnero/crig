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

    # A counter exactly as stated: only a JSON integer in the unsigned range is
    # a count (upstream's `as_u64`, which rejects a string, a float and a
    # negative). A full-width integer arrives as its decimal string from
    # `JSONUtils.parse_full_width`, so this reads that form only where the
    # reader is given the raw tokens (`#usage_of`).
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

    # The usage a reply body reports, read from its own tokens so a count beyond
    # the signed range keeps its exact value (pinned
    # `providers/gemini/completion.rs::usage_of`): input is the prompt plus the
    # hosted-tool prompt, output is the candidates plus the thoughts, and the
    # total is their sum, each saturating at the unsigned maximum. No
    # `usageMetadata` object reads as no report.
    def self.usage_of(text : String) : Crig::Completion::Usage?
      pull = JSON::PullParser.new(text)
      return unless pull.kind.begin_object?
      usage = nil.as(Crig::Completion::Usage?)
      pull.read_object do |key|
        if key == "usageMetadata" && pull.kind.begin_object?
          usage = usage_object(pull)
        else
          pull.skip
        end
      end
      usage
    end

    # The counters of a `usageMetadata` object, read strictly from each token: a
    # number in the unsigned range is a count; a string, a float, a negative or
    # a larger integer is not reported.
    private def self.usage_object(pull : JSON::PullParser) : Crig::Completion::Usage
      tools = nil.as(UInt64?)
      thoughts = nil.as(UInt64?)
      prompt = nil.as(UInt64?)
      candidates = nil.as(UInt64?)
      cached = nil.as(UInt64?)
      pull.read_object do |key|
        case key
        when "promptTokenCount"        then prompt = token_count(pull)
        when "candidatesTokenCount"    then candidates = token_count(pull)
        when "cachedContentTokenCount" then cached = token_count(pull)
        when "thoughtsTokenCount"      then thoughts = token_count(pull)
        when "toolUsePromptTokenCount" then tools = token_count(pull)
        else                                pull.skip
        end
      end
      input = Crig::Completion::Usage.saturated(prompt || 0_u64, tools || 0_u64)
      output = Crig::Completion::Usage.saturated(candidates || 0_u64, thoughts || 0_u64)
      Crig::Completion::Usage.new(
        input_tokens: input,
        output_tokens: output,
        total_tokens: Crig::Completion::Usage.saturated(input, output),
        cached_input_tokens: cached,
        reasoning_tokens: thoughts,
        tool_use_prompt_tokens: tools,
      )
    end

    # One counter token: only an unsigned integer literal is a count; any other
    # token is consumed and reads as no counter.
    private def self.token_count(pull : JSON::PullParser) : UInt64?
      unless pull.kind.int?
        pull.skip
        return
      end

      pull.read_raw.to_u64?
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
