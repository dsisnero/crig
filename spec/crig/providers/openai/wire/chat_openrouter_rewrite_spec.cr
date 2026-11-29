require "../../../../spec_helper"

# OpenRouter's native wire keeps the pinned history shape. The old raw helper
# and prompt-caching knob are compatibility surfaces registered for Phase 11;
# the knob must still mark the first system message without rewriting history.
private def openrouter_wire(prompt_caching : Bool = false) : Crig::Providers::OpenAI::Wire::Chat::ChatWire
  wire = chat_wire_config(
    provider: "openrouter",
    quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.openrouter,
  ).chat("openai/gpt-5.2")
  wire = wire.with_prompt_caching if prompt_caching
  wire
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

  it "keeps the old raw helper's reasoning rename pending its registered retirement" do
    rewritten = Crig::Providers::OpenAI::Wire::Chat::OpenRouterBody.apply(JSON.parse(%({
      "messages": [{"role": "assistant", "content": "visible", "reasoning_content": "private chain"}]
    })), false)

    assistant = rewritten["messages"].as_a[0]
    assistant["reasoning"].as_s.should eq("private chain")
    assistant.as_h.has_key?("reasoning_content").should be_false
  end

  it "preserves the pinned native image fidelity hint" do
    history = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.new(
          Crig::Completion::Message::Role::User,
          Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
            Crig::Completion::UserContent.image_url(
              "https://x.invalid/a.png",
              detail: Crig::Completion::ImageDetail::High,
            ).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
          ]),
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
          Crig::Completion::Message::Role::User,
          Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
            Crig::Completion::UserContent.image_url(
              "https://x.invalid/a.png",
              detail: Crig::Completion::ImageDetail::High,
            ).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
          ]),
        ),
      ],
    )

    body = openrouter_body(
      chat_wire_config.chat("gpt-4.1-nano")
        .encode(history, Crig::Wire::Mode::Unary)
    )
    body["messages"].as_a[0]["content"].as_a[0]["image_url"]["detail"].as_s.should eq("high")
  end

  it "marks the system prompt with an ephemeral cache control when caching is on" do
    request = Crig::Completion::Request::CompletionRequest.new(
      preamble: "be brief",
      chat_history: [Crig::Completion::Message.user("probe")],
    )

    cached = openrouter_body(openrouter_encode(openrouter_wire(prompt_caching: true), request))
    blocks = cached["messages"].as_a[0]["content"].as_a
    blocks.size.should eq(1)
    blocks[0]["type"].as_s.should eq("text")
    blocks[0]["text"].as_s.should eq("be brief")
    blocks[0]["cache_control"]["type"].as_s.should eq("ephemeral")

    plain = openrouter_body(openrouter_encode(openrouter_wire, request))
    uncached = plain["messages"].as_a[0]["content"].as_a.first
    uncached["text"].as_s.should eq("be brief")
    uncached.as_h.has_key?("cache_control").should be_false
  end

  it "marks only the last block of an array system prompt" do
    body = JSON.parse(%({
      "messages": [
        {"role": "system", "content": [
          {"type": "text", "text": "first"},
          {"type": "text", "text": "second"}
        ]},
        {"role": "user", "content": "probe"}
      ]
    }))

    rewritten = Crig::Providers::OpenAI::Wire::Chat::OpenRouterBody.apply(body, true)
    blocks = rewritten["messages"].as_a[0]["content"].as_a
    blocks[0].as_h.has_key?("cache_control").should be_false
    blocks[1]["cache_control"]["type"].as_s.should eq("ephemeral")
  end

  it "does not cache an OpenAI request" do
    request = Crig::Completion::Request::CompletionRequest.new(
      preamble: "be brief",
      chat_history: [Crig::Completion::Message.user("probe")],
    )

    cached = openrouter_body(
      chat_wire_config.chat("gpt-4.1-nano").with_prompt_caching
        .encode(request, Crig::Wire::Mode::Unary)
    )
    plain = openrouter_body(
      chat_wire_config.chat("gpt-4.1-nano")
        .encode(request, Crig::Wire::Mode::Unary)
    )
    cached.to_json.should eq(plain.to_json)
  end
end
