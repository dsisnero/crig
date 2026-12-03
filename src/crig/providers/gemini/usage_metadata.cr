require "base64"

module Crig::Providers::Gemini
  struct UsageMetadata
    include JSON::Serializable

    @[JSON::Field(key: "promptTokenCount")]
    getter prompt_token_count : Int32 = 0
    @[JSON::Field(key: "cachedContentTokenCount")]
    getter cached_content_token_count : Int32?
    @[JSON::Field(key: "candidatesTokenCount")]
    getter candidates_token_count : Int32?
    @[JSON::Field(key: "totalTokenCount")]
    getter total_token_count : Int32 = 0
    @[JSON::Field(key: "thoughtsTokenCount")]
    getter thoughts_token_count : Int32?
    @[JSON::Field(key: "toolUsePromptTokenCount")]
    getter tool_use_prompt_token_count : Int32?

    def initialize(
      @prompt_token_count : Int32,
      @cached_content_token_count : Int32? = nil,
      @candidates_token_count : Int32? = nil,
      @total_token_count : Int32 = 0,
      @thoughts_token_count : Int32? = nil,
      @tool_use_prompt_token_count : Int32? = nil,
    )
    end

    # One meaning for every provider: input is the prompt plus the
    # hosted-tool prompt, output is the candidates plus the thoughts, and
    # the total is their sum (upstream #2631). A counter the metadata did
    # not carry stays unknown: only the counts Gemini sent are reported.
    def token_usage : Crig::Completion::Usage
      tool_use = @tool_use_prompt_token_count.try(&.to_i64)
      thoughts = @thoughts_token_count.try(&.to_i64)
      input_tokens = @prompt_token_count.to_i64 + (tool_use || 0_i64)
      output_tokens = (@candidates_token_count.try(&.to_i64) || 0_i64) + (thoughts || 0_i64)
      Crig::Completion::Usage.new(
        input_tokens: input_tokens,
        output_tokens: output_tokens,
        total_tokens: input_tokens + output_tokens,
        cached_input_tokens: @cached_content_token_count.try(&.to_i64),
        reasoning_tokens: thoughts,
        tool_use_prompt_tokens: tool_use,
      )
    end
  end
end
