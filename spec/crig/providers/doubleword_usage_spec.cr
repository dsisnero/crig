require "../../spec_helper"

# Doubleword's Qwen3.5 replies report more reasoning tokens than completion
# tokens, so its dialect leaves the reasoning count unreported
# (upstream #2631, `Quirks::reliable_reasoning_count: false`).
describe "Doubleword usage reasoning quirk" do
  it "leaves the untrustworthy reasoning count unreported" do
    usage = Crig::Providers::OpenAI::OpenAIUsage.from_json(%({
      "prompt_tokens":10,"completion_tokens":5,"total_tokens":15,
      "completion_tokens_details":{"reasoning_tokens":50}
    }))

    # The shared OpenAI mapping reports it...
    usage.to_crig_usage.reasoning_tokens.should eq(50)
    # ...but Doubleword's dialect must not.
    usage.to_crig_usage(reliable_reasoning_count: false).reasoning_tokens.should eq(0)
  end

  it "drops reasoning from a streamed Doubleword usage" do
    # The dialect's end normalizes through its own quirk.
    stream = chat_stream([
      %({"object":"chat.completion.chunk",) +
      %("choices":[{"index":0,"delta":{"content":"hi"},"finish_reason":"stop"}],) +
      %("usage":{"prompt_tokens":10,"completion_tokens":5,"total_tokens":15,) +
      %("completion_tokens_details":{"reasoning_tokens":50}}}),
      CHAT_DONE,
    ], quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.doubleword)

    usage = stream.finish.usage
    usage.input_tokens.should eq(10)
    usage.output_tokens.should eq(5)
    usage.total_tokens.should eq(15)
    usage.reasoning_tokens.should be_nil
  end
end
