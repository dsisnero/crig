require "../../../../spec_helper"

# OpenRouter's Chat Completions body rewrite (characterization of upstream
# `providers::openai::wire::chat::finalize_openrouter` and
# `apply_openrouter_prompt_caching`, #2538; upstream pins the routes' caching
# difference in `wire/route/tests.rs`): hidden reasoning is respelled
# `reasoning`, image parts lose the shared fidelity hint, and prompt caching
# marks the first system message with an ephemeral `cache_control`.
private def openrouter_wire(prompt_caching : Bool = false) : Crig::Providers::OpenAI::Wire::Chat::ChatWire
  Crig::Providers::OpenAI::Wire::Chat::ChatWire.new(
    provider: "openrouter",
    model: "openai/gpt-5.2",
    quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.openrouter,
    prompt_caching: prompt_caching,
  )
end

private def openrouter_body(encoded : Crig::Wire::Encoded) : JSON::Any
  bytes = encoded.body.bytes || raise "a chat request body is bytes"
  JSON.parse(String.new(bytes))
end

describe "OpenAI Chat wire OpenRouter rewrite (v0.43)" do
  it "respells hidden reasoning as reasoning" do
    history = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.user("think first"),
        Crig::Completion::Message.new(
          Crig::Completion::Message::Role::Assistant,
          Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
            Crig::Completion::AssistantContent.reasoning("private chain", Crig::Completion::Issuer.new("openrouter"))
              .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
            Crig::Completion::AssistantContent.text("visible")
              .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
          ]),
        ),
      ],
    )

    body = openrouter_body(openrouter_wire.encode(history, Crig::Wire::Mode::Unary))
    assistant = body["messages"].as_a[1]
    assistant["reasoning"].as_s.should eq("private chain")
    assistant.as_h.has_key?("reasoning_content").should be_false
  end

  it "drops the shared image fidelity hint" do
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
    image.as_h.has_key?("detail").should be_false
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
      Crig::Providers::OpenAI::Wire::Chat::ChatWire.new(provider: "openai", model: "gpt-4.1-nano")
        .encode(history, Crig::Wire::Mode::Unary)
    )
    body["messages"].as_a[0]["content"].as_a[0]["image_url"]["detail"].as_s.should eq("high")
  end

  it "marks the system prompt with an ephemeral cache control when caching is on" do
    request = Crig::Completion::Request::CompletionRequest.new(
      preamble: "be brief",
      chat_history: [Crig::Completion::Message.user("probe")],
    )

    cached = openrouter_body(openrouter_wire(prompt_caching: true).encode(request, Crig::Wire::Mode::Unary))
    blocks = cached["messages"].as_a[0]["content"].as_a
    blocks.size.should eq(1)
    blocks[0]["type"].as_s.should eq("text")
    blocks[0]["text"].as_s.should eq("be brief")
    blocks[0]["cache_control"]["type"].as_s.should eq("ephemeral")

    plain = openrouter_body(openrouter_wire.encode(request, Crig::Wire::Mode::Unary))
    uncached = plain["messages"].as_a[0]["content"]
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
      Crig::Providers::OpenAI::Wire::Chat::ChatWire.new(
        provider: "openai",
        model: "gpt-4.1-nano",
        prompt_caching: true,
      ).encode(request, Crig::Wire::Mode::Unary)
    )
    plain = openrouter_body(
      Crig::Providers::OpenAI::Wire::Chat::ChatWire.new(
        provider: "openai",
        model: "gpt-4.1-nano",
      ).encode(request, Crig::Wire::Mode::Unary)
    )
    cached.to_json.should eq(plain.to_json)
  end
end
