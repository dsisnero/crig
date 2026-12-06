module Crig::Providers::OpenAI::Wire::Chat
  # Lenient projections of the classified raw Chat frame (pinned chat.rs).
  module NativeFields
    # The frame's field reads are the shared `JSONUtils::Lenient` vocabulary.
    def self.value(item : JSON::Any?, key : String) : JSON::Any?
      Crig::JSONUtils::Lenient.get(item, key)
    end

    def self.str(item : JSON::Any?, key : String) : String?
      Crig::JSONUtils::Lenient.str(item, key)
    end

    def self.array(item : JSON::Any?, key : String) : Array(JSON::Any)
      Crig::JSONUtils::Lenient.arr(item, key)
    end

    def self.at(item : JSON::Any?, *keys : String) : JSON::Any?
      keys.each { |key| item = value(item, key) }
      item
    end

    def self.count(item : JSON::Any?, *keys : String) : UInt64?
      at(item, *keys).try(&.as_i64?).try { |count| count >= 0 ? count.to_u64 : nil }
    end

    def self.custom?(item : JSON::Any) : Bool
      str(item, "type") == "custom"
    end

    def self.unknown_call?(item : JSON::Any) : Bool
      kind = str(item, "type")
      !kind.nil? && kind != "function" && kind != "custom"
    end

    def self.usage(raw : JSON::Any?, quirks : Quirks, cost : Crig::Completion::Cost?) : Crig::Completion::Usage
      return Crig::Completion::Usage.new(cost: cost) unless raw
      prompt = count(raw, "prompt_tokens")
      output = count(raw, "completion_tokens")
      total = count(raw, "total_tokens")
      audio = count(raw, "prompt_tokens_details", "audio_tokens") || 0_u64
      input = input_count(prompt, audio, output, total)
      output ||= total.try { |reported| reported > (input || 0_u64) ? reported - (input || 0_u64) : 0_u64 }
      Crig::Completion::Usage.new(input_tokens: input, output_tokens: output, total_tokens: total,
        cached_input_tokens: detail(raw, "prompt_tokens_details", "cached_tokens") || count(raw, "num_cached_tokens") || count(raw, "prompt_cache_hit_tokens"),
        cache_creation_input_tokens: detail(raw, "prompt_tokens_details", "cache_write_tokens"),
        reasoning_tokens: quirks.reliable_reasoning_count? ? detail(raw, "completion_tokens_details", "reasoning_tokens") : nil, cost: cost)
    end

    private def self.input_count(prompt : UInt64?, audio : UInt64, output : UInt64?, total : UInt64?) : UInt64?
      return prompt unless prompt && audio != 0 && total
      beside = Crig::Completion::Usage.saturated(prompt, audio)
      Crig::Completion::Usage.saturated(beside, output || 0_u64) == total ? beside : prompt
    end

    private def self.detail(raw : JSON::Any, object : String, key : String) : UInt64?
      count(raw, object, key) || (value(raw, object).try(&.as_h?) ? 0_u64 : nil)
    end
  end
end
