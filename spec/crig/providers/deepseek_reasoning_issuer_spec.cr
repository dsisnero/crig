require "../../spec_helper"

# Ported from `operation/completion/tests.rs`'s
# `deepseek_replays_only_its_own_reasoning` and its `history`/`assert_scoped`
# helpers (upstream #2580): DeepSeek replays only the reasoning it issued, and
# attributes the reasoning it decodes to itself.
private def deepseek_reasoning(issuer : String?, text : String) : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.new(
    Crig::Completion::AssistantContent::Kind::Reasoning,
    reasoning: Crig::Completion::Reasoning.new("#{text} thought"),
    reasoning_issuer: issuer.try { |name| Crig::Completion::Issuer.new(name) },
  )
end

private def deepseek_assistant(*parts : Crig::Completion::AssistantContent) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant,
    parts.map(&.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)).to_a,
  )
end

private def deepseek_history : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [
      Crig::Completion::Message.user("What is 2 + 2?"),
      deepseek_assistant(
        deepseek_reasoning("deepseek", "OWN"),
        deepseek_reasoning("another.provider", "FOREIGN"),
        deepseek_reasoning(nil, "UNSEALED"),
        Crig::Completion::AssistantContent.text("The answer is 4."),
      ),
      Crig::Completion::Message.user("And 3 + 3?"),
    ],
  )
end

describe "DeepSeek reasoning issuer (v0.43)" do
  it "replays only its own reasoning" do
    body = Crig::Providers::DeepSeek::DeepseekCompletionRequest
      .from_request("deepseek-v4-flash", deepseek_history)
      .to_json_value
      .to_json

    body.should contain("OWN")
    body.should_not contain("FOREIGN")
    body.should_not contain("UNSEALED")
  end

  it "attributes decoded reasoning_content to DeepSeek" do
    message = Crig::Providers::DeepSeek::Message.from_json_value(JSON.parse(%({
      "role":"assistant","content":"answer","reasoning_content":"step"
    })))

    reasoning = message.to_core_message.content
      .compact_map(&.as?(Crig::Completion::AssistantContent))
      .find(&.kind.reasoning?).not_nil!

    reasoning.reasoning_issuer.not_nil!.name.should eq("deepseek")
  end

  it "leaves out a turn holding only foreign reasoning" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.user("What is 2 + 2?"),
        deepseek_assistant(deepseek_reasoning("anthropic", "FOREIGN")),
        Crig::Completion::Message.user("And 3 + 3?"),
      ],
    )

    body = Crig::Providers::DeepSeek::DeepseekCompletionRequest
      .from_request("deepseek-v4-flash", request)
      .to_json_value
      .to_json

    body.should_not contain("FOREIGN")
    body.should_not contain("assistant")
  end
end
