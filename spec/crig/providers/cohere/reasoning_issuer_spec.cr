require "../../../spec_helper"

# Ported from the Cohere wire's `replayable_to` and completion's
# `reasoning.open(&ISSUER)` (upstream #2580): Cohere attributes the thinking it
# decodes to its own issuer, and replays a request through `replayable_to`, so
# reasoning another service issued never reaches the wire.
private def cohere_reasoning_content(issuer : String?) : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.new(
    Crig::Completion::AssistantContent::Kind::Reasoning,
    reasoning: Crig::Completion::Reasoning.new("step"),
    reasoning_issuer: issuer.try { |name| Crig::Completion::Issuer.new(name) },
  )
end

private def cohere_assistant(content : Crig::Completion::AssistantContent) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant,
    [content.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
  )
end

describe "Cohere reasoning issuer (v0.43)" do
  it "attributes a decoded thinking block to Cohere" do
    response = Crig::Providers::Cohere::CompletionResponse.from_json_value(JSON.parse(%({
      "id":"x","finish_reason":"COMPLETE",
      "message":{"role":"assistant","content":[{"type":"thinking","thinking":"step"}]}
    })))

    reasoning = response.to_crig_response.choice.find(&.kind.reasoning?).not_nil!
    reasoning.reasoning_issuer.not_nil!.name.should eq("cohere")
  end

  it "replays reasoning Cohere issued as a thinking block" do
    messages = Crig::Providers::Cohere::Message.from_core_message(
      cohere_assistant(cohere_reasoning_content("cohere")),
    )

    messages.first.assistant_content.first.kind.thinking?.should be_true
  end

  it "drops reasoning another service issued" do
    messages = Crig::Providers::Cohere::Message.from_core_message(
      cohere_assistant(cohere_reasoning_content("openai")),
    )

    messages.first.assistant_content.any?(&.kind.thinking?).should be_false
  end

  it "leaves out a turn holding only foreign reasoning before encoding" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [cohere_assistant(cohere_reasoning_content("openai"))],
    )

    expect_raises(Crig::Completion::CompletionError) do
      Crig::Providers::Cohere::CohereCompletionRequest.from_request("command-r", request)
    end
  end
end
