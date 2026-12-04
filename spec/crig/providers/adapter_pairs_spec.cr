require "../../spec_helper"

# The typed-tool pairing every adapter's request boundary keeps (upstream
# `providers/{anthropic,cohere,gemini/interactions_api,openai/responses_api}/
# */tests.rs::full_request_preserves_typed_tool_pairs_across_turns`, built on
# `providers/internal/wire_ids/tests.rs::{adapter_request, assert_adapter_pairs}`,
# #2613, #2617): a full transcript whose calls are answered out of order across
# intervening text encodes with every call and result spelled as the same wire
# id, and with three distinct ids — the provider's where it issued one, a
# request-local alias where rig did. Without it an assistant turn and the tool
# result answering it drift apart on the wire, and the provider rejects the
# request or answers the wrong call.
#
# Each cell drives the port's own request path for that provider: three encode
# through their wire (the message the provider actually receives), and Gemini's
# Interactions half through `Interactions.create_request_body`, which is
# upstream's `create_request_body` and the port's request builder for that
# route.
private def adapter_pairs_encoded_body(
  encoded : Crig::Wire::Encoded,
) : JSON::Any
  bytes = encoded.body.bytes || raise "the request body is bytes"
  JSON.parse(String.new(bytes))
end

private def adapter_pairs_anthropic_body : JSON::Any
  provider = Crig::Providers::Anthropic::AnthropicConfig.new(
    "test-key",
    "https://api.anthropic.com",
  )
  wire = provider.completion(Crig::Providers::Anthropic::CLAUDE_SONNET_4_6)
  adapter_pairs_encoded_body(wire.encode(adapter_pairs_request, Crig::Wire::Mode::Unary))
end

private def adapter_pairs_cohere_body : JSON::Any
  provider = Crig::Providers::Cohere::CohereConfig.new("test-key")
  wire = provider.completion(Crig::Providers::Cohere::COMMAND_A_03_2025)
  adapter_pairs_encoded_body(wire.encode(adapter_pairs_request, Crig::Wire::Mode::Unary))
end

private def adapter_pairs_gemini_body : JSON::Any
  wire = Crig::Providers::Gemini::GeminiConfig.new("k").interactions("test")
  adapter_pairs_encoded_body(wire.encode(adapter_pairs_request, Crig::Wire::Mode::Unary))
end

private def adapter_pairs_responses_body : JSON::Any
  config = Crig::Providers::OpenAI::OpenAIConfig.with_key(
    Crig::Providers::OpenAI::Wire::Dialects::OPENAI,
    "test-key",
  )
  wire = config.responses("gpt-4o")
  adapter_pairs_encoded_body(wire.encode(adapter_pairs_request, Crig::Wire::Mode::Unary))
end

describe "the adapter request boundary's typed tool pairs (v0.43)" do
  it "pairs every call with its result on Anthropic's Messages wire" do
    assert_adapter_pairs(adapter_pairs_anthropic_body)
  end

  it "pairs every call with its result on Cohere's Chat wire" do
    assert_adapter_pairs(adapter_pairs_cohere_body)
  end

  it "pairs every call with its result on Gemini's Interactions route, unary and streamed" do
    assert_adapter_pairs(adapter_pairs_gemini_body)
    wire = Crig::Providers::Gemini::GeminiConfig.new("k").interactions("test")
    assert_adapter_pairs(adapter_pairs_encoded_body(wire.encode(adapter_pairs_request, Crig::Wire::Mode::Streaming)))
  end

  it "pairs every call with its result on OpenAI's Responses wire" do
    assert_adapter_pairs(adapter_pairs_responses_body)
  end
end
