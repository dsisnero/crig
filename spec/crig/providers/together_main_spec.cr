require "../../spec_helper"

# Together's request rules as the v0.43 wire encodes them (upstream #2538):
# upstream builds the provider with `openai_vendor!(openai::wire::TOGETHER, …)`,
# whose dialect differs from the baseline in that structured output is per model
# and the chat path carries its own `/v1`. These cells pin the encoded body
# directly; `spec/crig/providers/together_wire_model_spec.cr` drives the same
# wire end to end over a socket.
private def together_wire_body(
  request : Crig::Completion::Request::CompletionRequest,
) : JSON::Any
  wire = Crig::Providers::OpenAI::Wire::Chat::ChatWire.new(
    provider: "together",
    model: Crig::Providers::Together::LLAMA_3_70B_INSTRUCT_TURBO,
    base_url: Crig::Providers::Together::TOGETHER_AI_BASE_URL,
    quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.together,
  )
  encoded = wire.encode(request, Crig::Wire::Mode::Unary)
  bytes = encoded.body.bytes || raise "a chat request body is bytes"
  JSON.parse(String.new(bytes))
end

private def together_wire_lookup_tool : Crig::Completion::ToolDefinition
  Crig::Completion::ToolDefinition.new(
    "lookup",
    "Look up a value",
    JSON.parse(%({"type":"object","properties":{}})),
  )
end

describe Crig::Providers::Together do
  it "supports direct and builder client initialization" do
    client = Crig::Providers::Together::Client.new("dummy-key")
    builder_client = Crig::Providers::Together::Client.builder.api_key("dummy-key").build

    client.api_key.token.should eq("dummy-key")
    builder_client.api_key.token.should eq("dummy-key")
  end

  it "refuses a turn whose messages all filter out before sending" do
    # Unsealed reasoning belongs to no issuer, so replay drops the only message
    # in the history — upstream's `replayable_to` refuses the turn before it is
    # converted or sent.
    assistant = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.reasoning("hidden").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
      ),
    )
    request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(assistant),
    )

    expect_raises(Crig::Completion::CompletionError, /no message is left once reasoning another service issued is left out/) do
      together_wire_body(request)
    end
  end

  it "serializes a required tool choice in the OpenAI-compatible dialect" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
      .tool(together_wire_lookup_tool)
      .tool_choice(Crig::Completion::ToolChoice.required)
      .build

    together_wire_body(request)["tool_choice"].as_s.should eq("required")
  end

  it "forwards max_tokens as the dialect's legacy cap" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
      .max_tokens(123_i64)
      .build

    payload = together_wire_body(request)
    payload["max_tokens"].as_i.should eq(123)
    payload.as_h.has_key?("max_completion_tokens").should be_false
  end

  it "rejects a non-array additional_params tools payload before sending" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
      .additional_params(JSON.parse(%({"tools":{"type":"function"}})))
      .build

    expect_raises(Crig::Completion::CompletionError, /additional_params\.tools/) do
      together_wire_body(request)
    end
  end

  it "serializes a forced specific tool as one OpenAI function object" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
      .tool(together_wire_lookup_tool)
      .tool_choice(Crig::Completion::ToolChoice.specific(["lookup"]))
      .build

    payload = together_wire_body(request)
    payload["tool_choice"]["type"].as_s.should eq("function")
    payload["tool_choice"]["function"]["name"].as_s.should eq("lookup")
  end

  it "rejects forcing more than one specific tool" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
      .tool(together_wire_lookup_tool)
      .tool_choice(Crig::Completion::ToolChoice.specific(["lookup", "search"]))
      .build

    expect_raises(Crig::Completion::CompletionError, /exactly one specific tool/) do
      together_wire_body(request)
    end
  end
end
