require "../../../spec_helper"

# Ported from the OpenAI wire's `replayable_to`/`issued_by` and
# `operation/completion/tests.rs` (upstream #2580): the OpenAI Chat dialect
# attributes the reasoning it decodes to its own issuer, and replays a request
# through `replayable_to`, so reasoning another service issued never reaches the
# wire.
private def openai_reasoning_content(issuer : String?) : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.new(
    Crig::Completion::AssistantContent::Kind::Reasoning,
    reasoning: Crig::Completion::Reasoning.new("step"),
    reasoning_issuer: issuer.try { |name| Crig::Completion::Issuer.new(name) },
  )
end

private def openai_assistant(*parts : Crig::Completion::AssistantContent) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant,
    parts.map(&.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)).to_a,
  )
end

describe "OpenAI Chat reasoning issuer (v0.43)" do
  it "attributes decoded reasoning_content to OpenAI" do
    body = JSON.parse(%({
      "id":"gen_1","object":"chat.completion","created":1,"model":"gpt-4o",
      "choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":"answer","reasoning_content":"step"}}],
      "usage":{"prompt_tokens":1,"completion_tokens":1,"total_tokens":2}
    }))

    message = Crig::Providers::OpenAI::Chat::CompletionResponse.from_json_value(body).choices.first.message
    reasoning = message.to_core_message.content.compact_map(&.as?(Crig::Completion::AssistantContent)).find(&.kind.reasoning?).not_nil!

    reasoning.reasoning_issuer.not_nil!.name.should eq("openai")
  end

  it "replays reasoning OpenAI issued as reasoning_content" do
    messages = Crig::Providers::OpenAI::Chat::Message.from_core_message(
      openai_assistant(Crig::Completion::AssistantContent.text("answer"), openai_reasoning_content("openai")),
    )

    messages.first.reasoning_content.should eq("step")
  end

  it "drops reasoning another service issued" do
    messages = Crig::Providers::OpenAI::Chat::Message.from_core_message(
      openai_assistant(Crig::Completion::AssistantContent.text("answer"), openai_reasoning_content("anthropic")),
    )

    messages.first.reasoning_content.should be_nil
  end

  it "leaves out a turn holding only foreign reasoning before encoding" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [openai_assistant(openai_reasoning_content("anthropic"))],
    )
    params = Crig::Providers::OpenAI::Chat::OpenAIRequestParams.new("gpt-4o", request)

    expect_raises(Crig::Completion::CompletionError) do
      Crig::Providers::OpenAI::Chat::CompletionRequest.from_openai_request_params(params)
    end
  end
end
