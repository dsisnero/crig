require "../../spec_helper"

# Moonshot's replay through the v0.43 wire: Moonshot replays only the reasoning
# it issued (upstream #2580), joined across blocks the way the shared assistant
# encoder spells it. The tool-choice rules its legacy builder carried
# (a `required` choice steered with an extra user turn, a specific one refused)
# now live on the wire and are characterized in
# `spec/crig/providers/openai/wire/chat_dialect_rewrite_spec.cr`; the provider's
# own requests are covered by `moonshot_wire_model_spec.cr`.
private def moonshot_wire_body(model : String, request : Crig::Completion::Request::CompletionRequest) : JSON::Any
  wire = Crig::Providers::OpenAI::Wire::Chat::ChatWire.new(
    provider: "moonshot",
    model: model,
    quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.moonshot,
  )
  encoded = wire.encode(request, Crig::Wire::Mode::Unary)
  bytes = encoded.body.bytes || raise "a chat request body is bytes"
  JSON.parse(String.new(bytes))
end

describe Crig::Providers::Moonshot do
  it "preserves assistant reasoning alongside a replayed tool call" do
    assistant = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
        Crig::Completion::AssistantContent.reasoning("tool planning", Crig::Completion::Issuer.new("moonshot")).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        Crig::Completion::AssistantContent.tool_call("call_1", "lookup", JSON.parse(%({}))).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
      ])
    )
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Continue.")
      .message(assistant)
      .build

    payload = moonshot_wire_body("kimi-k2-thinking", request)

    payload["messages"].as_a.first["reasoning_content"].as_s.should eq("tool planning")
  end

  it "joins replayed reasoning blocks with newlines" do
    assistant = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
        Crig::Completion::AssistantContent.reasoning("first thought", Crig::Completion::Issuer.new("moonshot")).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        Crig::Completion::AssistantContent.reasoning("second thought", Crig::Completion::Issuer.new("moonshot")).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        Crig::Completion::AssistantContent.text("done").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
      ])
    )
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Continue.")
      .message(assistant)
      .build

    payload = moonshot_wire_body("kimi-k2-thinking", request)

    payload["messages"].as_a.first["reasoning_content"].as_s.should eq("first thought\nsecond thought")
  end
end
