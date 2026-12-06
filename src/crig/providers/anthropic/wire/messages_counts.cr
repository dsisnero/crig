module Crig::Providers::Anthropic::Wire
  # Messages usage counters: cache counters live beside the uncached input.
  struct MessagesCounts
    getter input : UInt64?
    getter output : UInt64?
    getter cache_read : UInt64?
    getter cache_creation : UInt64?
    getter thinking : UInt64?

    def initialize(usage : JSON::Any? = nil)
      @input = count(usage, "/input_tokens")
      @output = count(usage, "/output_tokens")
      @cache_read = count(usage, "/cache_read_input_tokens")
      @cache_creation = count(usage, "/cache_creation_input_tokens")
      @thinking = count(usage, "/output_tokens_details/thinking_tokens")
    end

    def initialize(@input : UInt64?, @output : UInt64?, @cache_read : UInt64?, @cache_creation : UInt64?, @thinking : UInt64?)
    end

    # A counter the provider may spell as a number or a numeric string
    # (upstream `Counts::of`'s pointer reads).
    private def count(usage : JSON::Any?, pointer : String) : UInt64?
      Crig::JSONUtils::Lenient.as_u64_lenient(Crig::JSONUtils::Lenient.at(usage, pointer))
    end

    def terminal(usage : JSON::Any?) : self
      final = self.class.new(usage)
      self.class.new(final.input.try { |count| count > 0 ? count : nil } || @input, final.output,
        final.cache_read || @cache_read, final.cache_creation || @cache_creation, final.thinking)
    end

    def usage : Crig::Completion::Usage
      input = @input.try do |count|
        Crig::Completion::Usage.saturated(
          Crig::Completion::Usage.saturated(count, @cache_read || 0_u64),
          @cache_creation || 0_u64,
        )
      end
      total = input.try { |count| @output.try { |output| Crig::Completion::Usage.saturated(count, output) } }
      Crig::Completion::Usage.new(input_tokens: input, output_tokens: @output, total_tokens: total,
        cached_input_tokens: @cache_read, cache_creation_input_tokens: @cache_creation, reasoning_tokens: @thinking)
    end
  end
end
