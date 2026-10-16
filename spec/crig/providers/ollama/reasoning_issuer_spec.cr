require "../../../spec_helper"

# Ported from `operation/completion/tests.rs`'s `a_local_runtime_replays_only_its_own_reasoning`
# and the Ollama wire's `replayable_to` (upstream #2580): Ollama attributes the
# thinking it decodes to its own issuer, and replays a request through
# `replayable_to`, so reasoning another service issued never reaches the wire.
private def ollama_reasoning_content(issuer : String?) : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.new(
    Crig::Completion::AssistantContent::Kind::Reasoning,
    reasoning: Crig::Completion::Reasoning.new("step"),
    reasoning_issuer: issuer.try { |name| Crig::Completion::Issuer.new(name) },
  )
end

private def ollama_assistant(content : Crig::Completion::AssistantContent) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant,
    [content.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
  )
end

describe "Ollama reasoning issuer (v0.43)" do
  it "attributes decoded thinking to Ollama" do
    response = Crig::Providers::Ollama::CompletionResponse.from_json(%({
      "model":"qwen3","created_at":"2023-08-04T19:22:45.499127Z",
      "message":{"role":"assistant","content":"answer","thinking":"let me think","tool_calls":[]},
      "done":true
    }))

    reasoning = response.to_completion_response.choice.find(&.kind.reasoning?).not_nil!
    reasoning.reasoning_issuer.not_nil!.name.should eq("ollama")
  end

  it "replays reasoning Ollama issued as thinking" do
    messages = Crig::Providers::Ollama::Message.from_core_message(
      ollama_assistant(ollama_reasoning_content("ollama")),
    )

    messages.first.thinking.should eq("step")
  end

  it "drops reasoning another service issued" do
    messages = Crig::Providers::Ollama::Message.from_core_message(
      ollama_assistant(ollama_reasoning_content("openai")),
    )

    messages.first.thinking.should be_nil
  end

  it "leaves out a turn holding only foreign reasoning before encoding" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [ollama_assistant(ollama_reasoning_content("openai"))],
    )

    expect_raises(Crig::Completion::CompletionError) do
      Crig::Providers::Ollama::OllamaCompletionRequest.from_request("llama3", request)
    end
  end
end
