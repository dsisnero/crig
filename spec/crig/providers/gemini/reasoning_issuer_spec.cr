require "../../../spec_helper"

# Ported from `operation/completion/tests.rs`'s `gemini_replays_only_its_own_reasoning`
# (upstream #2580): Gemini attributes the thought parts it decodes to its own
# issuer, and replays a request through `replayable_to`, so reasoning another
# service issued never reaches the wire.
private def gemini_reasoning_content(issuer : String?) : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.new(
    Crig::Completion::AssistantContent::Kind::Reasoning,
    reasoning: Crig::Completion::Reasoning.new_with_signature("thought", "sig"),
    reasoning_issuer: issuer.try { |name| Crig::Completion::Issuer.new(name) },
  )
end

private def gemini_assistant(content : Crig::Completion::AssistantContent) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant,
    [content.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
  )
end

describe "Gemini reasoning issuer (v0.43)" do
  it "attributes a decoded thought part to Gemini" do
    completion = gemini_unary(
      %({"candidates":[{"content":{"role":"model","parts":[{"text":"thought","thought":true}]},"finishReason":"STOP"}]})
    )
    origin = completion.origin.should_not be_nil
    origin.provider.should eq(Crig::Providers::Gemini::PROVIDER_NAME)
    origin.api.as_str.should eq("gemini.generate_content")
    completion.choice.first.native_item.should eq(JSON.parse(%({"text":"thought","thought":true})))
  end

  it "replays reasoning Gemini issued" do
    content = Crig::Providers::Gemini::Content.from_message(gemini_assistant(gemini_reasoning_content(Crig::Providers::Gemini::PROVIDER_NAME)))

    content.parts.size.should eq(1)
    content.parts.first.thought.should be_true
  end

  it "drops reasoning another service issued" do
    content = Crig::Providers::Gemini::Content.from_message(gemini_assistant(gemini_reasoning_content("openai")))

    content.parts.should be_empty
  end

  it "leaves out a turn holding only foreign reasoning before encoding" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [gemini_assistant(gemini_reasoning_content("openai"))],
    )

    expect_raises(Crig::ProviderError) do
      Crig::Providers::Gemini.create_request_body(request)
    end
  end
end
