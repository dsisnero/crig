require "../../../../spec_helper"

# OpenRouter's native wire keeps the pinned history shape; the prompt-cache
# marker is the `cache` generation option's (`options.cr`), not a wire knob.
private def openrouter_wire : Crig::Providers::OpenAI::Wire::Chat::ChatWire
  chat_wire_config(
    provider: "openrouter",
    quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.openrouter,
  ).chat("openai/gpt-5.2")
end

private def openrouter_body(encoded : Crig::Wire::Encoded) : JSON::Any
  bytes = encoded.body.bytes || raise "a chat request body is bytes"
  JSON.parse(String.new(bytes))
end

private def openrouter_encode(wire : Crig::Providers::OpenAI::Wire::Chat::ChatWire, request : Crig::Completion::Request::CompletionRequest)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  wire.encode(prepared, Crig::Wire::Mode::Unary)
end

describe "OpenAI Chat wire OpenRouter finalization and compatibility" do
  it "replays native reasoning details without inventing a reasoning string" do
    reasoning = Crig::Completion::AssistantContent.reasoning("private chain")
      .with_native(JSON.parse(%({"reasoning_details":[{"type":"reasoning.text","text":"private chain"}]})))
    history = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.user("think first"),
        Crig::Completion::Message.assistant(Crig::Completion::AssistantMessage.new(
          [reasoning, Crig::Completion::AssistantContent.text("visible")],
          Crig::Completion::Origin.new("openai.chat", "openrouter", "openai/gpt-5.2"),
        )),
      ],
    )

    body = openrouter_body(openrouter_encode(openrouter_wire, history))
    assistant = body["messages"].as_a[1]
    assistant.should eq(JSON.parse(%({"role":"assistant","content":"visible","reasoning_details":[{"type":"reasoning.text","text":"private chain"}]})))
  end

  it "preserves the pinned native image fidelity hint" do
    history = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.new(
          Crig::Completion::Message::Role::User, [
          Crig::Completion::UserContent.image_url(
            "https://x.invalid/a.png",
            detail: Crig::Completion::ImageDetail::High,
          ).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        ].map { |part| part.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent) },
        ),
      ],
    )

    body = openrouter_body(openrouter_wire.encode(history, Crig::Wire::Mode::Unary))
    image = body["messages"].as_a[0]["content"].as_a[0]["image_url"]
    image["url"].as_s.should eq("https://x.invalid/a.png")
    image["detail"].as_s.should eq("high")
  end

  it "leaves the image hint alone for the OpenAI dialect" do
    history = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.new(
          Crig::Completion::Message::Role::User, [
          Crig::Completion::UserContent.image_url(
            "https://x.invalid/a.png",
            detail: Crig::Completion::ImageDetail::High,
          ).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        ].map { |part| part.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent) },
        ),
      ],
    )

    body = openrouter_body(
      chat_wire_config.chat("gpt-4.1-nano")
        .encode(history, Crig::Wire::Mode::Unary)
    )
    body["messages"].as_a[0]["content"].as_a[0]["image_url"]["detail"].as_s.should eq("high")
  end
end
