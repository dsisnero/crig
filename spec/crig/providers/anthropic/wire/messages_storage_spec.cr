require "../../../../spec_helper"

# A stored Messages wire (upstream `providers/anthropic/wire.rs::Messages`,
# #2548): the wire is plain data a host stores in configuration and reloads,
# and the credential inside it is never written out — a reloaded wire carries
# none until one is supplied again, exactly as a stored `AnthropicConfig` does.
private alias StoredMessagesWire = Crig::Providers::Anthropic::Wire::Messages
private alias StoredMessagesConfig = Crig::Providers::Anthropic::AnthropicConfig
private alias StoredMessagesTtl = Crig::Providers::Anthropic::CacheTtl

private def stored_messages_wire : StoredMessagesWire
  StoredMessagesConfig.new("sk-ant-stored", "https://api.anthropic.com")
    .completion(Crig::Providers::Anthropic::CLAUDE_SONNET_4_6)
    .with_default_max_tokens(4_096)
    .with_prompt_caching
    .with_automatic_caching_1h
    .with_static_prefix_cache_ttl(StoredMessagesTtl::OneHour)
    .with_strict_tools
end

private def stored_messages_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("Reply with exactly: parity probe")],
    preamble: "System prompt",
    max_tokens: 32,
  )
end

describe "a stored Anthropic Messages wire" do
  it "writes the shape upstream derives" do
    stored = JSON.parse(stored_messages_wire.to_json)

    stored["provider"].as_h.keys.sort.should eq(%w[api_key base_url betas dialect version])
    # No key material, ever.
    stored["provider"]["api_key"].as_s.should eq("[redacted]")
    stored["model"].as_s.should eq(Crig::Providers::Anthropic::CLAUDE_SONNET_4_6)
    stored["default_max_tokens"].as_i.should eq(4_096)
    stored["prompt_caching"].as_bool.should be_true
    stored["automatic_caching"].as_bool.should be_true
    # The TTLs are the ones the request carries, not the variant names.
    stored["automatic_caching_ttl"].as_s.should eq("1h")
    stored["static_prefix_cache_ttl"].as_s.should eq("1h")
    stored["strict_tools"].as_bool.should be_true

    # The other lifetime stores by its own name.
    prefix_only = StoredMessagesConfig.new("sk", "https://api.anthropic.com")
      .completion(Crig::Providers::Anthropic::CLAUDE_SONNET_4_6)
      .with_static_prefix_cache_ttl(StoredMessagesTtl::FiveMinutes)
    JSON.parse(prefix_only.to_json)["static_prefix_cache_ttl"].as_s.should eq("5m")
  end

  it "writes an absent TTL as null rather than dropping the key" do
    stored = JSON.parse(
      StoredMessagesConfig.new("sk", "https://api.anthropic.com")
        .completion(Crig::Providers::Anthropic::CLAUDE_SONNET_4_6)
        .to_json,
    )

    stored["automatic_caching_ttl"].raw.should be_nil
    stored["static_prefix_cache_ttl"].raw.should be_nil
  end

  it "reloads without its credential, and takes one again" do
    stored = stored_messages_wire.to_json
    stored.should_not contain("sk-ant-stored")

    reloaded = StoredMessagesWire.from_json(stored)
    reloaded.provider.api_key.expose.should be_empty
    reloaded.model.should eq(Crig::Providers::Anthropic::CLAUDE_SONNET_4_6)
    reloaded.default_max_tokens.should eq(4_096)
    reloaded.prompt_caching?.should be_true
    reloaded.automatic_caching_ttl.should eq(StoredMessagesTtl::OneHour)
    reloaded.static_prefix_cache_ttl.should eq(StoredMessagesTtl::OneHour)
    reloaded.strict_tools?.should be_true

    # A host supplies the credential again; the headers carry it and nothing
    # else changes.
    restored = StoredMessagesWire.new(
      reloaded.provider.with_api_key("sk-ant-live"),
      reloaded.model,
      prompt_caching: reloaded.prompt_caching?,
      automatic_caching: reloaded.automatic_caching?,
      automatic_caching_ttl: reloaded.automatic_caching_ttl,
      strict_tools: reloaded.strict_tools?,
      static_prefix_cache_ttl: reloaded.static_prefix_cache_ttl,
      default_max_tokens: reloaded.default_max_tokens,
    )
    encoded = restored.encode(stored_messages_request, Crig::Wire::Mode::Unary)
    encoded.request.headers["x-api-key"].should eq("sk-ant-live")
  end

  it "encodes the same request after a store and reload" do
    live = stored_messages_wire
    reloaded = StoredMessagesWire.from_json(live.to_json)

    live_body = live.encode(stored_messages_request, Crig::Wire::Mode::Unary)
    reloaded_body = reloaded.encode(stored_messages_request, Crig::Wire::Mode::Unary)

    JSON.parse(String.new(reloaded_body.body.bytes.not_nil!)).should eq(
      JSON.parse(String.new(live_body.body.bytes.not_nil!)),
    )
    # The two wires agree about what they are, too.
    reloaded.describe.name.should eq(live.describe.name)
    reloaded.describe.model.should eq(live.describe.model)
  end

  it "stores the family's other wires the same way" do
    # A verify wire and a listing wire are their configuration alone: the
    # endpoint and headers are the dialect's.
    config = StoredMessagesConfig.new("sk-ant-stored", "https://api.anthropic.com")
    [
      Crig::Providers::Anthropic::Wire::Verify.new(config),
      Crig::Providers::Anthropic::Wire::Models.new(config),
    ].each do |wire|
      stored = JSON.parse(wire.to_json)
      stored.as_h.keys.should eq(["provider"])
      stored["provider"]["api_key"].as_s.should eq("[redacted]")
      stored.to_json.should_not contain("sk-ant-stored")
    end

    reloaded = Crig::Providers::Anthropic::Wire::Verify.from_json(
      Crig::Providers::Anthropic::Wire::Verify.new(config).to_json,
    )
    reloaded.provider.api_key.expose.should be_empty
    reloaded.describe.name.should eq("anthropic")
  end

  it "ignores a field this build does not model, as the wire's derive does" do
    # The wire has no `deny_unknown_fields`; its provider does, and that still
    # refuses one.
    stored = JSON.parse(stored_messages_wire.to_json)
    stored.as_h["stream"] = JSON.parse("true")

    reloaded = StoredMessagesWire.from_json(stored.to_json)
    reloaded.model.should eq(Crig::Providers::Anthropic::CLAUDE_SONNET_4_6)

    provider = JSON.parse(stored_messages_wire.to_json)["provider"].as_h
    provider["stream"] = JSON.parse("true")
    expect_raises(ArgumentError, /stream/) do
      StoredMessagesConfig.from_json_value(JSON.parse(provider.to_json))
    end
  end
end
