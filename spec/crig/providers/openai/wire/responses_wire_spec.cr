require "../../../../spec_helper"

# The Responses wire's descriptor and request encoding (ported from
# `providers/openai/responses_api/wire/tests.rs`, upstream #2538): the mode
# decides whether the body asks for a stream and how the reply is framed, the
# codex contract always asks for one and accepts a reply that names no content
# type, and the xAI contract declares that native structured output does not
# compose with tools.
#
# The codex parameter subset is exercised through the provider that posts the
# request (`spec/crig/providers/chatgpt_dialect_spec.cr`), which builds it with
# this wire's `responses_request`, rather than pinned twice.
private def responses_wire_openai : Crig::Providers::OpenAI::Responses
  Crig::Providers::OpenAI::Responses.new(
    provider: "openai",
    model: "gpt-4o",
  )
end

private def responses_wire_chatgpt : Crig::Providers::OpenAI::Responses
  Crig::Providers::OpenAI::Responses.new(
    provider: "chatgpt",
    model: "gpt-5.4",
    base_url: "https://chatgpt.com/backend-api/codex",
    contract: Crig::Providers::OpenAI::Wire::ResponsesContract::Codex,
    system_instructions: Crig::Providers::OpenAI::SystemInstructionsPlacement::AllInstructions,
    instructions: Crig::Providers::ChatGPT::DEFAULT_INSTRUCTIONS,
  )
end

private def responses_wire_xai : Crig::Providers::OpenAI::Responses
  Crig::Providers::OpenAI::Responses.new(
    provider: "xai",
    model: "grok-4",
    base_url: "https://api.x.ai",
    contract: Crig::Providers::OpenAI::Wire::ResponsesContract::Xai,
    system_instructions: Crig::Providers::OpenAI::SystemInstructionsPlacement::InputSystemMessages,
    path: "/v1/responses",
  )
end

private def responses_wire_prompt : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("say hi")],
  )
end

private def responses_wire_body(encoded : Crig::Wire::Encoded) : JSON::Any
  bytes = encoded.body.bytes || raise "a Responses request body is bytes"
  JSON.parse(String.new(bytes))
end

private def responses_wire_encoded_body(
  wire : Crig::Providers::OpenAI::Responses,
  mode : Crig::Wire::Mode,
) : JSON::Any
  responses_wire_body(wire.encode(responses_wire_prompt, mode))
end

describe Crig::Providers::OpenAI::Responses do
  it "asks for a stream only when the mode streams" do
    wire = responses_wire_openai

    responses_wire_encoded_body(wire, Crig::Wire::Mode::Streaming)["stream"]?
      .should eq(JSON.parse("true"))
    responses_wire_encoded_body(wire, Crig::Wire::Mode::Unary)["stream"]?
      .should be_nil

    wire.encode(responses_wire_prompt, Crig::Wire::Mode::Unary).framing
      .should eq(Crig::HttpClient::Framing::Whole)
    wire.encode(responses_wire_prompt, Crig::Wire::Mode::Streaming).framing
      .should eq(Crig::HttpClient::Framing::Sse)
  end

  it "always streams and relaxes the content type for the codex contract" do
    encoded = responses_wire_chatgpt.encode(
      responses_wire_prompt,
      Crig::Wire::Mode::Unary,
    )

    encoded.framing.should eq(Crig::HttpClient::Framing::Sse)
    encoded.relaxed_content_type?.should be_true
    responses_wire_body(encoded)["stream"]?.should eq(JSON.parse("true"))
  end

  it "keeps the content type strict and the framing whole for a codex-free unary call" do
    encoded = responses_wire_openai.encode(
      responses_wire_prompt,
      Crig::Wire::Mode::Unary,
    )

    encoded.relaxed_content_type?.should be_false
  end

  it "does not compose native structured output with tools on the xAI contract" do
    responses_wire_openai.describe.capabilities.completion
      .composes_native_output_with_tools?.should be_true
    responses_wire_chatgpt.describe.capabilities.completion
      .composes_native_output_with_tools?.should be_true
    responses_wire_xai.describe.capabilities.completion
      .composes_native_output_with_tools?.should be_false
  end

  it "addresses each dialect's own endpoint" do
    openai = responses_wire_openai.encode(responses_wire_prompt, Crig::Wire::Mode::Unary)
    # OpenAI's base URL already carries the version, so the path is bare.
    openai.request.resource.should eq("/v1/responses")
    openai.route.should eq("/responses")

    xai = responses_wire_xai.encode(responses_wire_prompt, Crig::Wire::Mode::Unary)
    # xAI's base URL is the bare host; the endpoint lives under `/v1`.
    xai.request.resource.should eq("/v1/responses")
    xai.route.should eq("/v1/responses")
  end

  it "reports the descriptor, route and request id header it speaks for" do
    wire = responses_wire_openai
    encoded = wire.encode(responses_wire_prompt, Crig::Wire::Mode::Unary)

    wire.describe.name.should eq("openai")
    wire.describe.model.should eq("gpt-4o")
    encoded.route.should eq("/responses")
    encoded.request_id_header.should eq("x-request-id")
    encoded.request.method.should eq("POST")
    encoded.request.headers["Content-Type"].should eq("application/json")
  end

  it "addresses the model and carries the turn through the shared conversion" do
    body = responses_wire_encoded_body(
      responses_wire_openai,
      Crig::Wire::Mode::Unary,
    )

    body["model"].as_s.should eq("gpt-4o")
    body["input"].as_a.size.should eq(1)
    body["input"][0]["role"].as_s.should eq("user")
  end

  it "puts the wire's own tools beside the caller's" do
    wire = responses_wire_openai.with_tool(
      Crig::Providers::OpenAI::ResponsesToolDefinition.function(
        "lookup",
        "Look something up.",
        JSON.parse(%({"type":"object","properties":{}})),
      )
    )
    body = responses_wire_encoded_body(wire, Crig::Wire::Mode::Unary)

    body["tools"].as_a.map(&.["name"].as_s).should eq(["lookup"])
  end
end
