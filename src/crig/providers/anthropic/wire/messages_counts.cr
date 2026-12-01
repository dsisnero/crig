require "./messages_fields"

module Crig::Providers::Anthropic::Wire
  # Messages usage counters: cache counters live beside the uncached input.
  struct MessagesCounts
    getter input : Int64?
    getter output : Int64?
    getter cache_read : Int64?
    getter cache_creation : Int64?
    getter thinking : Int64?

    def initialize(usage : JSON::Any? = nil)
      @input = count(usage, "input_tokens")
      @output = count(usage, "output_tokens")
      @cache_read = count(usage, "cache_read_input_tokens")
      @cache_creation = count(usage, "cache_creation_input_tokens")
      @thinking = count(MessagesFields.value(usage, "output_tokens_details"), "thinking_tokens")
    end

    def initialize(@input : Int64?, @output : Int64?, @cache_read : Int64?, @cache_creation : Int64?, @thinking : Int64?)
    end

    private def count(usage : JSON::Any?, key : String) : Int64?
      Crig::JSONUtils.lenient_u64(MessagesFields.value(usage, key))
    end

    def terminal(usage : JSON::Any?) : self
      final = self.class.new(usage)
      self.class.new(final.input.try { |count| count > 0 ? count : nil } || @input, final.output,
        final.cache_read || @cache_read, final.cache_creation || @cache_creation, final.thinking)
    end

    def usage : Crig::Completion::Usage
      input = @input.try { |count| count + (@cache_read || 0_i64) + (@cache_creation || 0_i64) }
      total = input.try { |count| @output.try { |output| count + output } }
      Crig::Completion::Usage.new(input_tokens: input, output_tokens: @output, total_tokens: total,
        cached_input_tokens: @cache_read, cache_creation_input_tokens: @cache_creation, reasoning_tokens: @thinking)
    end
  end
end
