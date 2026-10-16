require "../../../spec_helper"

# Ported from `operation/completion/tests.rs`'s `anthropic_replays_only_its_own_reasoning`
# (upstream #2580): the Anthropic dialect attributes the reasoning it decodes to
# its own issuer, and replays a request through `replayable_to`, so reasoning
# another service issued never reaches the wire.
private def anthropic_reasoning_content(issuer : String?) : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.new(
    Crig::Completion::AssistantContent::Kind::Reasoning,
    reasoning: Crig::Completion::Reasoning.new([Crig::Completion::ReasoningContent.text("weigh it", "sig")]),
    reasoning_issuer: issuer.try { |name| Crig::Completion::Issuer.new(name) },
  )
end

private def anthropic_assistant(*parts : Crig::Completion::AssistantContent) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant,
    parts.map(&.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)).to_a,
  )
end

describe "Anthropic reasoning issuer (v0.43)" do
  describe "decode" do
    it "attributes a thinking block to Anthropic" do
      core = Crig::Providers::Anthropic::Content.thinking("weigh it", "sig").to_core_assistant_content
      core.reasoning_issuer.not_nil!.name.should eq("anthropic")
    end

    it "attributes a redacted thinking block to Anthropic" do
      core = Crig::Providers::Anthropic::Content.redacted_thinking("opaque").to_core_assistant_content
      core.reasoning_issuer.not_nil!.name.should eq("anthropic")
    end
  end

  describe "encode" do
    it "replays reasoning Anthropic issued" do
      converted = Crig::Providers::Anthropic::Message.anthropic_content_from_assistant_content(
        anthropic_reasoning_content("anthropic"),
      )
      converted.should_not be_empty
      converted.first.kind.thinking?.should be_true
    end

    it "drops reasoning another service issued" do
      converted = Crig::Providers::Anthropic::Message.anthropic_content_from_assistant_content(
        anthropic_reasoning_content("openai"),
      )
      converted.should be_empty
    end

    it "leaves out a turn holding only foreign reasoning before encoding" do
      request = Crig::Completion::Request::CompletionRequest.new(
        chat_history: [anthropic_assistant(anthropic_reasoning_content("openai"))],
        max_tokens: 16,
      )
      params = Crig::Providers::Anthropic::AnthropicRequestParams.new("claude-sonnet-4-5", request)

      expect_raises(Crig::Completion::CompletionError) do
        Crig::Providers::Anthropic::AnthropicCompletionRequest.from_params(params)
      end
    end
  end
end
