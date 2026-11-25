require "../../spec_helper"

# The `ReplyExtras` door on a response (upstream
# `CompletionResponse::extras`/`extras_lossy`, `TYPED_OPTIONS` §2.6, Phase 5):
# a reply's typed extras are read only through the marker whose `PROVIDER`
# produced it, and another provider's marker reads nil off the same reply.
#
# Each cell here is the half of its upstream cell that the door unblocks — the
# values themselves are pinned, against the same recordings and documents, by
# that provider's `extension_spec.cr` (which must stay green). Crystal has no
# associated types, so the door names the marker's `PROVIDER` and its extras type
# where upstream writes `reply.extras::<P>()`; `#extras_lossy` is the port's
# `extras_lossy`.

private alias CResponse = Crig::Completion::CompletionResponse(JSON::Any)
private alias Foreign = Crig::Providers::Mistral::MistralExtras

# A reply the driver would have folded: its provider, the API of the route that
# answered, and the provider's own document.
private def door_reply(
  provider : String,
  api : String,
  document : JSON::Any,
) : CResponse
  CResponse.new(
    [] of Crig::Completion::AssistantContent,
    Crig::Completion::Usage.new,
    document,
    provider: provider,
    normalized_raw: document,
    api: api,
  )
end

private def door_reply(provider : String, api : String, scenario : String, index : Int32 = 0) : CResponse
  door_reply(provider, api, JSON.parse(extension_recorded_reply(scenario, index)))
end

describe "the reply-extras door" do
  # `src/providers/deepseek/extension/tests.rs::test::extras_from_a_unary_recording`
  it "reads DeepSeek's extras and nothing through another marker" do
    reply = door_reply("deepseek", "openai.chat", "deepseek/portability_matrix/from_openai_responses")
    extras = reply.extras("deepseek", Crig::Providers::DeepSeek::DeepSeekExtras).not_nil!
    extras.prompt_cache_hit_tokens.should eq(256)
    reply.extras("mistral", Foreign).should be_nil
  end

  # `src/providers/perplexity/extension/tests.rs::test::extras_from_a_unary_recording`
  it "reads Perplexity's extras and nothing through another marker" do
    reply = door_reply("perplexity", "openai.chat",
      "perplexity/agent/completion_with_perplexity_options")
    extras = reply.extras("perplexity", Crig::Providers::Perplexity::PerplexityExtras).not_nil!
    extras.cost.not_nil!.total_cost.should eq(0.00508)
    reply.extras("mistral", Foreign).should be_nil
  end

  # `src/providers/mistral/extension/tests.rs::test::extras_from_a_unary_recording`
  it "reads Mistral's extras and nothing through another marker" do
    reply = door_reply("mistral", "openai.chat",
      "mistral/multimodal_content/blocking_raw_model_sends_audio")
    extras = reply.extras("mistral", Crig::Providers::Mistral::MistralExtras).not_nil!
    extras.service_tier.should eq("standard")
    reply.extras("deepseek", Crig::Providers::DeepSeek::DeepSeekExtras).should be_nil
  end

  # `src/providers/venice/extension/tests.rs::test::extras_from_a_unary_recording`
  it "reads Venice's extras and nothing through another marker" do
    reply = door_reply("venice", "openai.chat", "venice/agent/completion_smoke")
    extras = reply.extras("venice", Crig::Providers::Venice::VeniceExtras).not_nil!
    extras.cost.not_nil!.usd.should eq(0.0002562)
    reply.extras("mistral", Foreign).should be_nil
  end

  # `src/providers/azure/extension/tests.rs::test::extras_from_a_recorded_content_filtered_reply`
  # (upstream reads the same Copilot recording, since no Azure one exists)
  it "reads Azure's extras and nothing through another marker" do
    reply = door_reply("azure.openai", "openai.chat", "copilot/agent/completion_smoke")
    extras = reply.extras("azure.openai", Crig::Providers::Azure::AzureExtras).not_nil!
    extras.content_filter_results.should_not be_nil
    reply.extras("mistral", Foreign).should be_nil
  end

  # `src/providers/xai/extension/tests.rs::test::responses_extras_from_unary_recordings`
  it "reads xAI's Responses extras and nothing through another marker" do
    reply = door_reply("xai", "openai.responses", "xai/agent/completion_smoke")
    extras = reply.extras("xai", Crig::Providers::XAI::XaiExtras).not_nil!
    extras.cost_in_usd_ticks.should_not be_nil
    reply.extras("mistral", Foreign).should be_nil
  end

  # `src/providers/xai/extension/tests.rs::test::chat_extras_from_a_built_reply`
  it "reads a built xAI chat reply's extras" do
    document = JSON.parse(%({
      "choices": [{"message": {"content": "hi"}, "finish_reason": "stop"}],
      "usage": {"cost_in_usd_ticks": 12500000, "num_sources_used": 2}
    }))
    reply = door_reply("xai", "openai.chat", document)
    extras = reply.extras("xai", Crig::Providers::XAI::XaiExtras).not_nil!
    extras.num_sources_used.should eq(2)
    reply.extras("openai", Crig::Providers::OpenAI::OpenAiExtras).should be_nil
  end

  # `src/providers/copilot/extension/tests.rs::test::chat_extras_from_a_unary_recording`
  # (which also asserts a foreign marker reads `None`)
  it "reads Copilot's chat extras and nothing through another marker" do
    reply = door_reply("copilot", "openai.chat", "copilot/agent/completion_smoke")
    extras = reply.extras("copilot", Crig::Providers::Copilot::CopilotExtras).not_nil!
    extras.copilot_usage.should_not be_nil
    reply.extras("mistral", Foreign).should be_nil
  end

  # `src/providers/copilot/extension/tests.rs::test::responses_extras_from_a_unary_recording`
  it "reads Copilot's Responses extras" do
    reply = door_reply("copilot", "openai.responses", "copilot/reasoning_roundtrip/nonstreaming")
    reply.extras("copilot", Crig::Providers::Copilot::CopilotExtras).not_nil!.copilot_usage.should_not be_nil
    reply.extras("azure.openai", Crig::Providers::Azure::AzureExtras).should be_nil
  end

  # `src/providers/minimax/extension/tests.rs::test::extras_from_a_built_reply`
  it "reads a built MiniMax reply's extras and nothing through another marker" do
    document = JSON.parse(%({
      "choices": [{"message": {"reasoning_details": [{"type": "reasoning.text", "text": "hm"}]}}],
      "base_resp": {"status_code": 0, "status_msg": ""}
    }))
    reply = door_reply("minimax", "openai.chat", document)
    reply.extras("minimax", Crig::Providers::MiniMax::MiniMaxExtras).not_nil!
      .base_resp.not_nil!["status_code"].as_i.should eq(0)
    reply.extras("mistral", Foreign).should be_nil
  end

  # `src/providers/minimax/extension/tests.rs::test::extras_read_the_messages_stop_fields`
  it "reads a MiniMax Messages reply's stop fields and nothing through another marker" do
    document = JSON.parse(%({
      "type": "message", "id": "msg_1", "model": "MiniMax-M2.7", "role": "assistant",
      "content": [{"type": "text", "text": "alpha"}],
      "stop_reason": "stop_sequence", "stop_sequence": "alpha",
      "usage": {"input_tokens": 1, "output_tokens": 1}
    }))
    reply = door_reply("minimax", "anthropic.messages", document)
    reply.extras("minimax", Crig::Providers::MiniMax::MiniMaxExtras).not_nil!
      .stop_reason.should eq("stop_sequence")
    reply.extras("anthropic", Crig::Providers::Anthropic::AnthropicExtras).should be_nil
  end

  # `src/providers/zai/extension/tests.rs::test::extras_from_a_built_reply`
  it "reads a built Z.AI reply's extras and nothing through another marker" do
    reply = door_reply("zai", "openai.chat", JSON.parse(%({"request_id": "req-9"})))
    reply.extras("zai", Crig::Providers::ZAI::ZaiExtras).not_nil!.request_id.should eq("req-9")
    reply.extras("mistral", Foreign).should be_nil
  end

  # `src/providers/zai/extension/tests.rs::test::extras_read_the_messages_stop_fields`
  it "reads a Z.AI Messages reply's stop fields and nothing through another marker" do
    document = JSON.parse(%({
      "type": "message", "id": "msg_1", "model": "glm-4.6", "role": "assistant",
      "content": [{"type": "text", "text": "alpha"}],
      "stop_reason": "stop_sequence", "stop_sequence": "alpha",
      "usage": {"input_tokens": 1, "output_tokens": 1}
    }))
    reply = door_reply("zai", "anthropic.messages", document)
    reply.extras("zai", Crig::Providers::ZAI::ZaiExtras).not_nil!.stop_sequence.should eq("alpha")
    reply.extras("anthropic", Crig::Providers::Anthropic::AnthropicExtras).should be_nil
  end

  # `src/providers/moonshot/extension/tests.rs::test::extras_from_a_built_reply`
  it "reads a built Moonshot reply's extras and nothing through another marker" do
    document = JSON.parse(%({
      "choices": [{"message": {"content": "hi"}, "usage": {"prompt_tokens": 3}}],
      "usage": {"prompt_tokens_details": {"cached_tokens": 1}}
    }))
    reply = door_reply("moonshot", "openai.chat", document)
    reply.extras("moonshot", Crig::Providers::Moonshot::MoonshotExtras).not_nil!
    reply.extras("mistral", Foreign).should be_nil
  end

  # `src/providers/moonshot/extension/tests.rs::test::extras_read_the_messages_stop_fields`
  it "reads a Moonshot Messages reply's stop fields and nothing through another marker" do
    document = JSON.parse(%({
      "type": "message", "id": "msg_1", "model": "kimi-k2", "role": "assistant",
      "content": [{"type": "text", "text": "alpha"}],
      "stop_reason": "end_turn", "usage": {"input_tokens": 1, "output_tokens": 1}
    }))
    reply = door_reply("moonshot", "anthropic.messages", document)
    reply.extras("moonshot", Crig::Providers::Moonshot::MoonshotExtras).not_nil!
      .stop_reason.should eq("end_turn")
    reply.extras("anthropic", Crig::Providers::Anthropic::AnthropicExtras).should be_nil
  end

  # `src/providers/xiaomimimo/extension/tests.rs::test::extras_from_a_built_reply`
  it "reads a built Xiaomi MiMo reply's annotations and nothing through another marker" do
    document = JSON.parse(%({
      "choices": [{"message": {"content": "hi", "annotations": [{"type": "url_citation"}]}}]
    }))
    reply = door_reply("xiaomimimo", "openai.chat", document)
    reply.extras("xiaomimimo", Crig::Providers::XiaomiMimo::XiaomiMimoExtras).not_nil!
      .annotations.not_nil!.size.should eq(1)
    reply.extras("mistral", Foreign).should be_nil
  end

  # `src/providers/xiaomimimo/extension/tests.rs::test::extras_read_the_messages_stop_fields`
  it "reads a Xiaomi MiMo Messages reply's stop fields and nothing through another marker" do
    document = JSON.parse(%({
      "type": "message", "id": "msg_1", "model": "mimo-v2", "role": "assistant",
      "content": [{"type": "text", "text": "alpha"}],
      "stop_reason": "end_turn", "usage": {"input_tokens": 1, "output_tokens": 1}
    }))
    reply = door_reply("xiaomimimo", "anthropic.messages", document)
    reply.extras("xiaomimimo", Crig::Providers::XiaomiMimo::XiaomiMimoExtras).not_nil!
      .stop_reason.should eq("end_turn")
    reply.extras("anthropic", Crig::Providers::Anthropic::AnthropicExtras).should be_nil
  end

  # `src/providers/together/extension/tests.rs::test::extras_from_a_built_reply`
  it "reads a built Together reply's extras and nothing through another marker" do
    document = JSON.parse(%({
      "choices": [{"message": {"content": "hi", "reasoning": "because"}, "finish_reason": "stop"}],
      "warnings": ["a warning"]
    }))
    reply = door_reply("together", "openai.chat", document)
    reply.extras("together", Crig::Providers::Together::TogetherExtras).not_nil!
      .warnings.not_nil!.size.should eq(1)
    reply.extras("mistral", Foreign).should be_nil
  end

  # `src/providers/anthropic/extension/tests.rs::test::extras_are_none_for_another_provider_and_an_error_for_another_route`
  it "reads nothing for another provider and refuses another route's document" do
    document = JSON.parse(%({"id": "msg_1", "stop_reason": "end_turn"}))
    reply = door_reply("openai", "openai.chat", document)
    reply.extras("anthropic", Crig::Providers::Anthropic::AnthropicExtras).should be_nil

    messages = door_reply("anthropic", "anthropic.messages", document)
    messages.extras("anthropic", Crig::Providers::Anthropic::AnthropicExtras).should_not be_nil
    # The marker's own read refuses a route it does not speak.
    openai = door_reply("anthropic", "openai.chat", document)
    expect_raises(JSON::ParseException) do
      openai.extras("anthropic", Crig::Providers::Anthropic::AnthropicExtras)
    end
  end

  # Upstream's `extras_lossy`: the empty view where the strict door reads nil or
  # raises.
  it "reads the empty view when the strict door cannot read" do
    document = JSON.parse(%({"request_id": "req-1"}))
    reply = door_reply("zai", "openai.chat", document)
    reply.extras_lossy("mistral", Foreign).service_tier.should be_nil
  end
end
