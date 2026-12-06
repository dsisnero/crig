require "base64"

module Crig::Providers::Gemini
  struct UsageMetadata
    include JSON::Serializable

    @[JSON::Field(key: "promptTokenCount")]
    getter prompt_token_count : UInt64 = 0_u64
    @[JSON::Field(key: "cachedContentTokenCount")]
    getter cached_content_token_count : UInt64?
    @[JSON::Field(key: "candidatesTokenCount")]
    getter candidates_token_count : UInt64?
    @[JSON::Field(key: "totalTokenCount")]
    getter total_token_count : UInt64 = 0_u64
    @[JSON::Field(key: "thoughtsTokenCount")]
    getter thoughts_token_count : UInt64?
    @[JSON::Field(key: "toolUsePromptTokenCount")]
    getter tool_use_prompt_token_count : UInt64?

    def initialize(
      @prompt_token_count : UInt64,
      @cached_content_token_count : UInt64? = nil,
      @candidates_token_count : UInt64? = nil,
      @total_token_count : UInt64 = 0_u64,
      @thoughts_token_count : UInt64? = nil,
      @tool_use_prompt_token_count : UInt64? = nil,
    )
    end

    # One meaning for every provider: input is the prompt plus the
    # hosted-tool prompt, output is the candidates plus the thoughts, and
    # the total is their sum (upstream #2631). A counter the metadata did
    # not carry stays unknown: only the counts Gemini sent are reported.
    def token_usage : Crig::Completion::Usage
      tool_use = @tool_use_prompt_token_count
      thoughts = @thoughts_token_count
      input_tokens = Crig::Completion::Usage.saturated(@prompt_token_count, tool_use || 0_u64)
      output_tokens = Crig::Completion::Usage.saturated(@candidates_token_count || 0_u64, thoughts || 0_u64)
      Crig::Completion::Usage.new(
        input_tokens: input_tokens,
        output_tokens: output_tokens,
        total_tokens: Crig::Completion::Usage.saturated(input_tokens, output_tokens),
        cached_input_tokens: @cached_content_token_count,
        reasoning_tokens: thoughts,
        tool_use_prompt_tokens: tool_use,
      )
    end
  end
end
