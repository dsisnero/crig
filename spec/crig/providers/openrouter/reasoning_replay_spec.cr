require "../../../spec_helper"

# Ported from `operation/completion/tests.rs`'s
# `openrouter_replays_only_its_own_reasoning` and its `history`/`assert_scoped`
# helpers (upstream #2580): an OpenRouter request replays the reasoning its
# upstream issuers accept and leaves out another provider's.
private def openrouter_reasoning(issuer : String, text : String) : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.new(
    Crig::Completion::AssistantContent::Kind::Reasoning,
    reasoning: Crig::Completion::Reasoning.new(
      [
        Crig::Completion::ReasoningContent.text("#{text} thought", "#{text}-sig"),
        Crig::Completion::ReasoningContent.encrypted("#{text}-encrypted"),
      ],
      "rs_#{text}",
    ),
    reasoning_issuer: Crig::Completion::Issuer.new(issuer),
  )
end

private def openrouter_assistant(*parts : Crig::Completion::AssistantContent) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant,
    parts.map(&.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)).to_a,
  )
end

describe "OpenRouter reasoning replay (v0.43)" do
  it "replays only the reasoning its upstream issuers accept" do
    assistant = openrouter_assistant(
      openrouter_reasoning("openrouter", "OWN"),
      openrouter_reasoning("another.provider", "FOREIGN"),
      Crig::Completion::AssistantContent.text("The answer is 4."),
    )
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.user("What is 2 + 2?"),
        assistant,
      ],
    )

    body = Crig::Providers::OpenRouter::CompletionModel
      .build_request("openai/gpt-5.2", request, false)
      .to_json_value
      .to_json

    body.should contain("OWN")
    body.should_not contain("FOREIGN")
  end

  it "replays a gateway-issued turn for a family model" do
    assistant = openrouter_assistant(openrouter_reasoning("openrouter", "OWN"))
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [assistant],
    )

    body = Crig::Providers::OpenRouter::CompletionModel
      .build_request("openai/gpt-5.2", request, false)
      .to_json_value
      .to_json

    body.should contain("OWN")
  end
end
