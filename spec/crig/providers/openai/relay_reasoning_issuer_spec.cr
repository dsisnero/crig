require "../../../spec_helper"

# Ported from `operation/completion/tests.rs` (upstream #2580): a relaying
# dialect replays only the reasoning it issued, while a gateway replays the
# requested model's upstream family plus reasoning stamped with the gateway
# alone. The shared OpenAI Chat codec carries the dialect's gateway name.
private def relay_reasoning(issuer : String, text : String) : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.new(
    Crig::Completion::AssistantContent::Kind::Reasoning,
    reasoning: Crig::Completion::Reasoning.new("#{text} thought"),
    reasoning_issuer: Crig::Completion::Issuer.new(issuer),
  )
end

private def relay_assistant(*parts : Crig::Completion::AssistantContent) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant,
    parts.map(&.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)).to_a,
  )
end

private def relay_history(own : String, foreign : String = "another.provider") : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [
      Crig::Completion::Message.user("What is 2 + 2?"),
      relay_assistant(
        relay_reasoning(own, "OWN"),
        relay_reasoning(foreign, "FOREIGN"),
        Crig::Completion::AssistantContent.text("The answer is 4."),
      ),
      Crig::Completion::Message.user("And 3 + 3?"),
    ],
  )
end

private def relay_body(request : Crig::Completion::Request::CompletionRequest, model : String, gateway : String, upstream : Bool = false) : String
  params = Crig::Providers::OpenAI::Chat::OpenAIRequestParams.new(
    model,
    request,
    gateway: gateway,
    upstream_reasoning_issuer: upstream,
  )
  Crig::Providers::OpenAI::Chat::CompletionRequest
    .from_openai_request_params(params)
    .to_json_value
    .to_json
end

describe "OpenAI Chat relay reasoning issuers (v0.43)" do
  it "replays only the reasoning a relaying dialect issued" do
    body = relay_body(relay_history("groq"), "llama-3.3-70b-versatile", "groq")

    body.should contain("OWN")
    body.should_not contain("FOREIGN")
  end

  it "drops reasoning another OpenAI-compatible dialect issued" do
    body = relay_body(relay_history("openai"), "llama-3.3-70b-versatile", "groq")

    body.should_not contain("OWN")
  end

  it "keeps the codec's own issuer when no gateway is named" do
    request = relay_history("openai")
    body = Crig::Providers::OpenAI::Chat::CompletionRequest
      .from_openai_request_params(
        Crig::Providers::OpenAI::Chat::OpenAIRequestParams.new("gpt-4o", request)
      )
      .to_json_value
      .to_json

    body.should contain("OWN")
    body.should_not contain("FOREIGN")
  end

  it "replays a gateway's upstream family" do
    body = relay_body(relay_history("openrouter/openai"), "openai/gpt-5.2", "openrouter", upstream: true)

    body.should contain("OWN")
  end

  it "drops reasoning from a family the requested model is not served by" do
    body = relay_body(
      relay_history("openrouter/anthropic", "anthropic"),
      "openai/gpt-5.2",
      "openrouter",
      upstream: true,
    )

    body.should_not contain("OWN")
    body.should_not contain("FOREIGN")
  end

  it "replays reasoning stamped with the gateway alone" do
    body = relay_body(relay_history("openrouter"), "openai/gpt-5.2", "openrouter", upstream: true)

    body.should contain("OWN")
  end

  it "leaves out a turn holding only foreign reasoning" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.user("What is 2 + 2?"),
        relay_assistant(relay_reasoning("anthropic", "FOREIGN")),
        Crig::Completion::Message.user("And 3 + 3?"),
      ],
    )

    body = relay_body(request, "llama-3.3-70b-versatile", "groq")

    body.should_not contain("FOREIGN")
    body.should_not contain("assistant")
  end
end
