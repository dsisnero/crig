require "../../../spec_helper"

# A Gemini answer text part's signature rides on the text it signed (upstream
# `providers/gemini/mod.rs`'s `GEMINI_TEXT_EXTRAS_KEY`/`text_thought_signature`/
# `text_signature_extras`, #2580): Gemini may sign an answer text rather than a
# thought, and the signature belongs to that part, so it travels in the core
# text's `AdditionalParams` under the `gemini` key — the extras slot only the
# Gemini API codecs read. Without it a replayed text part loses the signature
# and the service rejects the replay.
private alias GeminiTextExtras = Crig::Providers::Gemini

private def gemini_signed_text(signature : String = "sig-text") : Crig::Completion::Text
  extras = GeminiTextExtras.text_signature_extras(
    GeminiTextExtras::GEMINI_TEXT_EXTRAS_KEY,
    signature,
  )
  Crig::Completion::Text.new("signed answer", extras)
end

describe "a Gemini text part's signature (v0.43)" do
  it "records the signature under the Gemini extras key, and reads it back" do
    extras = GeminiTextExtras.text_signature_extras(
      GeminiTextExtras::GEMINI_TEXT_EXTRAS_KEY,
      "sig-1",
    )
    extras.should_not be_nil
    extras = extras.not_nil!
    extras["gemini"]["thoughtSignature"].as_s.should eq("sig-1")

    text = Crig::Completion::Text.new("answer", extras)
    GeminiTextExtras.text_thought_signature(text).should eq("sig-1")
  end

  it "does not read a signature another service recorded" do
    other = JSON.parse(%({"openai_responses":{"thoughtSignature":"sig-1"}}))
    text = Crig::Completion::Text.new("answer", other)

    GeminiTextExtras.text_thought_signature(text).should be_nil
  end

  it "re-encodes a replayed text part with the signature it carried" do
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.text("signed answer", gemini_signed_text.additional_params),
      ),
    )

    content = Crig::Providers::Gemini::Content.from_message(message)
    content.parts.size.should eq(1)
    JSON.parse(content.parts.first.to_json)["thoughtSignature"].as_s.should eq("sig-text")
  end

  it "round-trips a signed answer text through serde" do
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.text("signed answer", gemini_signed_text.additional_params),
      ),
    )

    restored = Crig::Completion::Message.from_json(message.to_json)
    text = restored.content.first.as(Crig::Completion::AssistantContent).text.not_nil!
    GeminiTextExtras.text_thought_signature(text).should eq("sig-text")
  end

  it "reaches no other wire" do
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.text("signed answer", gemini_signed_text.additional_params),
      ),
    )
    request = Crig::Completion::Request::CompletionRequest.new(chat_history: [message])

    # The signature is Gemini's: an OpenAI-shaped body states no
    # `thoughtSignature`, because only the Gemini codecs read the extras.
    wire = Crig::Providers::OpenAI::OpenAIConfig
      .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "sk-test")
      .chat("gpt-4o")
    encoded = wire.encode(request, Crig::Wire::Mode::Unary)
    String.new(encoded.body.bytes.not_nil!).includes?("thoughtSignature").should be_false
  end

  it "keeps a signature-only reasoning block replayable" do
    reasoning = Crig::Completion::Reasoning.new(
      [Crig::Completion::ReasoningContent.text("", "sig-only")],
    )
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.new(
          Crig::Completion::AssistantContent::Kind::Reasoning,
          reasoning: reasoning,
          reasoning_issuer: Crig::Completion::Issuer.new(GeminiTextExtras::ISSUER),
        ),
      ),
    )

    content = Crig::Providers::Gemini::Content.from_message(message)
    content.parts.size.should eq(1)
    JSON.parse(content.parts.first.to_json)["thoughtSignature"].as_s.should eq("sig-only")
  end

  it "keeps a signed answer text when a reply folds into the conversation" do
    body = %({
      "candidates":[{"content":{"parts":[{"text":"signed answer","thoughtSignature":"sig-text"}],"role":"model"},
                     "finishReason":"STOP"}],
      "usageMetadata":{"promptTokenCount":3,"candidatesTokenCount":2,"totalTokenCount":5}
    })

    response = Crig::Providers::Gemini::GenerateContentResponse.from_json(body)
    content = response.to_completion_response.choice.first
    content.kind.text?.should be_true

    # The signature survives on the text, not on the part's own field alone, so
    # a replayed turn can state it again.
    GeminiTextExtras.text_thought_signature(content.text.not_nil!).should eq("sig-text")
  end
end
