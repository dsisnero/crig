require "../../../../spec_helper"

# The remaining Chat wire dialect branches (characterization of upstream
# `providers::openai::wire::chat::{prepare, finalize}`, #2538): llama.cpp and
# Moonshot refuse a tool choice their API cannot honor, Moonshot steers
# `required` with an extra turn, and the Hugging Face router qualifies a model
# for the sub-provider it routes to. Upstream has no cassette for these
# branches; the cells pin the messages and bodies the wire produces.
private def dialect_wire(
  provider : String,
  quirks : Crig::Providers::OpenAI::Wire::Chat::Quirks,
  model : String = "m",
  sub_route : Crig::Providers::OpenAI::Wire::SubRoute = Crig::Providers::OpenAI::Wire::SubRoute.default,
) : Crig::Providers::OpenAI::Wire::Chat::ChatWire
  Crig::Providers::OpenAI::Wire::Chat::ChatWire.new(
    provider: provider,
    model: model,
    quirks: quirks,
    sub_route: sub_route,
  )
end

private def dialect_body(encoded : Crig::Wire::Encoded) : JSON::Any
  bytes = encoded.body.bytes || raise "a chat request body is bytes"
  JSON.parse(String.new(bytes))
end

private def dialect_tool : Crig::Completion::ToolDefinition
  Crig::Completion::ToolDefinition.new("add", "add two numbers", JSON.parse(%({"type":"object","properties":{}})))
end

private def dialect_request(choice : Crig::Completion::ToolChoice) : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    [Crig::Completion::Message.user("hi")],
    tools: [dialect_tool],
    tool_choice: choice,
  )
end

describe "OpenAI Chat wire llama.cpp, Moonshot and Hugging Face rewrites (v0.43)" do
  it "refuses a specific-function tool choice for llama.cpp" do
    error = expect_raises(Crig::Completion::CompletionError) do
      dialect_wire("llamacpp", Crig::Providers::OpenAI::Wire::Chat::Quirks.llamacpp)
        .encode(dialect_request(Crig::Completion::ToolChoice.specific(["f"])), Crig::Wire::Mode::Unary)
    end

    error.message.should eq(
      "RequestError: llama.cpp cannot force a specific tool: `llama-server` accepts only " \
      "`auto`, `none` or `required` for tool_choice and silently treats anything else as " \
      "`auto`, so requesting `f` would return whichever tool the model picked. Use " \
      "`ToolChoice::Required` to force a call, or advertise only `f` in `tools`."
    )
  end

  it "leaves a `required` tool choice for llama.cpp untouched" do
    body = dialect_body(
      dialect_wire("llamacpp", Crig::Providers::OpenAI::Wire::Chat::Quirks.llamacpp)
        .encode(dialect_request(Crig::Completion::ToolChoice.required), Crig::Wire::Mode::Unary)
    )

    body["tool_choice"].as_s.should eq("required")
  end

  it "refuses a specific-function tool choice for Moonshot" do
    error = expect_raises(Crig::Completion::CompletionError) do
      dialect_wire("moonshot", Crig::Providers::OpenAI::Wire::Chat::Quirks.moonshot)
        .encode(dialect_request(Crig::Completion::ToolChoice.specific(["f"])), Crig::Wire::Mode::Unary)
    end

    error.message.should eq("RequestError: Moonshot does not support forcing a specific tool")
  end

  it "steers a `required` tool choice for Moonshot with an extra user turn" do
    body = dialect_body(
      dialect_wire("moonshot", Crig::Providers::OpenAI::Wire::Chat::Quirks.moonshot)
        .encode(dialect_request(Crig::Completion::ToolChoice.required), Crig::Wire::Mode::Unary)
    )

    body["tool_choice"].as_s.should eq("auto")
    messages = body["messages"].as_a
    messages.size.should eq(2)
    messages[1]["role"].as_s.should eq("user")
    messages[1]["content"].as_s.should eq("Please select a tool to handle the current issue.")
  end

  it "qualifies a Fireworks model for the Hugging Face router" do
    wire = dialect_wire(
      "huggingface",
      Crig::Providers::OpenAI::Wire::Chat::Quirks.huggingface,
      model: "llama-3.3-70b",
      sub_route: Crig::Providers::OpenAI::Wire::SubRoute.fireworks,
    )

    body = dialect_body(wire.encode(dialect_request(Crig::Completion::ToolChoice.auto), Crig::Wire::Mode::Unary))
    body["model"].as_s.should eq("accounts/fireworks/models/llama-3.3-70b")
  end

  it "qualifies an already-prefixed Fireworks model once" do
    wire = dialect_wire(
      "huggingface",
      Crig::Providers::OpenAI::Wire::Chat::Quirks.huggingface,
      model: "accounts/fireworks/models/llama-3.3-70b",
      sub_route: Crig::Providers::OpenAI::Wire::SubRoute.fireworks,
    )

    body = dialect_body(wire.encode(dialect_request(Crig::Completion::ToolChoice.auto), Crig::Wire::Mode::Unary))
    body["model"].as_s.should eq("accounts/fireworks/models/llama-3.3-70b")
  end

  it "leaves a model unchanged for the router's other backends" do
    wire = dialect_wire(
      "huggingface",
      Crig::Providers::OpenAI::Wire::Chat::Quirks.huggingface,
      model: "llama-3.3-70b",
      sub_route: Crig::Providers::OpenAI::Wire::SubRoute.together,
    )

    body = dialect_body(wire.encode(dialect_request(Crig::Completion::ToolChoice.auto), Crig::Wire::Mode::Unary))
    body["model"].as_s.should eq("llama-3.3-70b")
  end

  it "sends the Chat body a forced function choice spells" do
    body = dialect_body(
      dialect_wire("openai", Crig::Providers::OpenAI::Wire::Chat::Quirks.openai)
        .encode(dialect_request(Crig::Completion::ToolChoice.specific(["add"])), Crig::Wire::Mode::Unary)
    )

    body["tool_choice"].should eq(JSON.parse(%({"type":"function","function":{"name":"add"}})))
  end

  it "refuses a specific choice naming more than one function" do
    error = expect_raises(Crig::Completion::CompletionError) do
      dialect_wire("openai", Crig::Providers::OpenAI::Wire::Chat::Quirks.openai)
        .encode(
          dialect_request(Crig::Completion::ToolChoice.specific(["add", "subtract"])),
          Crig::Wire::Mode::Unary,
        )
    end

    error.message.should eq("RequestError: Provider only supports forcing exactly one specific tool")
  end
end

describe Crig::Providers::OpenAI::Wire::SubRoute do
  it "names the router's slugs and only qualifies Fireworks models" do
    sub_route = Crig::Providers::OpenAI::Wire::SubRoute

    sub_route.fireworks.model_identifier("llama-3.3-70b")
      .should eq("accounts/fireworks/models/llama-3.3-70b")
    sub_route.fireworks.model_identifier("accounts/fireworks/models/llama-3.3-70b")
      .should eq("accounts/fireworks/models/llama-3.3-70b")
    sub_route.together.model_identifier("llama-3.3-70b").should eq("llama-3.3-70b")

    sub_route.hf_inference.slug.should eq("hf-inference/models")
    sub_route.fireworks.slug.should eq("fireworks-ai")
    sub_route.custom("my-route").slug.should eq("my-route")

    # Only the router's own backend serves the model-routed endpoints.
    sub_route.hf_inference.serves_model_routed_endpoints?.should be_true
    sub_route.together.serves_model_routed_endpoints?.should be_false
    sub_route.default.should eq(sub_route.hf_inference)
  end
end
