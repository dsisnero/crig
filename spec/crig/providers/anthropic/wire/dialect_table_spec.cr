require "../../../../spec_helper"

# Anthropic's Messages-format dialect table (upstream `providers/anthropic/wire.rs`,
# #2548): the endpoint defaults and capabilities the Messages wire, the
# Anthropic-compatible gateways (Z.AI, MiniMax, Moonshot, Xiaomi MiMo) and
# `AnthropicConfig` all state as data. A dialect is an identity, so its stored
# form is its registered name — a modified or unknown one is an error rather
# than a lost payload.
#
# Cells ported from `providers/anthropic/wire/tests.rs`:
# `a_dialect_round_trips_by_name_and_rejects_an_unknown_one`,
# `a_gateway_defaults_max_tokens_to_its_one_documented_ceiling` and
# `a_base_url_that_already_names_the_endpoint_is_trimmed`.
private alias TableDialects = Crig::Providers::Anthropic::Wire::Dialects
private alias TableDialect = Crig::Providers::Anthropic::Wire::Dialect
private alias TableWire = Crig::Providers::Anthropic::Wire

describe "Anthropic's Messages-format dialect table (upstream #2548)" do
  it "round-trips every dialect by name" do
    TableDialects.all.each do |dialect|
      json = dialect.to_json
      json.should eq(%("#{dialect.name}"))
      TableDialect.from_json(json).should eq(dialect)
    end
  end

  it "rejects an unknown dialect name" do
    error = expect_raises(TableWire::DialectError) do
      TableDialect.from_json(%("not-a-provider"))
    end
    error.message.to_s.should contain("not-a-provider")
  end

  it "refuses to persist a modified dialect by name" do
    error = expect_raises(TableWire::DialectError) do
      TableDialects::ZAI.with_base_url("https://proxy.example.com/anthropic").to_json
    end
    error.message.to_s.should contain("cannot be persisted by name")
  end

  it "reaches every dialect by name, in declaration order" do
    TableDialects.all.map(&.name).should eq(%w[anthropic zai minimax moonshot xiaomimimo])
    TableDialects.all.each do |dialect|
      TableDialects.by_name(dialect.name).should eq(dialect),
        "#{dialect.name} is missing from the lookup table"
    end
    TableDialects.by_name("not-a-provider").should be_nil
  end

  it "records each Messages-format provider's identity and quirks" do
    expected = [
      {TableDialects::ANTHROPIC, "anthropic", "https://api.anthropic.com", "ANTHROPIC_API_KEY", "ANTHROPIC_BASE_URL", true},
      {TableDialects::ZAI, "zai", "https://api.z.ai/api/anthropic", "ZAI_API_KEY", "ZAI_ANTHROPIC_API_BASE", false},
      {TableDialects::MINIMAX, "minimax", "https://api.minimax.io/anthropic", "MINIMAX_API_KEY", "MINIMAX_ANTHROPIC_API_BASE", false},
      {TableDialects::MOONSHOT, "moonshot", "https://api.moonshot.ai/anthropic", "MOONSHOT_API_KEY", "MOONSHOT_ANTHROPIC_API_BASE", false},
      {TableDialects::XIAOMIMIMO, "xiaomimimo", "https://api.xiaomimimo.com/anthropic/v1", "XIAOMI_MIMO_API_KEY", "XIAOMI_MIMO_ANTHROPIC_API_BASE", false},
    ]

    expected.each do |dialect, name, base_url, api_key_env, base_url_env, strict|
      dialect.name.should eq(name)
      dialect.base_url.should eq(base_url)
      dialect.api_key_env.should eq(api_key_env)
      dialect.base_url_env.should eq(base_url_env)
      dialect.request_id_header.should eq("request-id")
      dialect.quirks.strict_tool_schemas?.should eq(strict)
    end
  end

  it "defaults max_tokens by model for Anthropic and to one ceiling for a gateway" do
    # Anthropic's published per-model output limits, and no invented default for
    # a model it does not know.
    TableDialects::ANTHROPIC.default_max_tokens("claude-haiku-4-5").should eq(64_000)
    TableDialects::ANTHROPIC.default_max_tokens("some-unknown-model").should be_nil
    TableDialects::ANTHROPIC.default_max_tokens("claude-sonnet-5-5").should eq(128_000)
    # A dated snapshot of a 128K model is that model.
    TableDialects::ANTHROPIC.default_max_tokens("claude-sonnet-5-5-20260101").should eq(128_000)

    # A gateway documents one ceiling rather than per-model limits, so an
    # unrecognized model still gets a usable default.
    TableDialects::ZAI.default_max_tokens("some-unknown-model").should eq(4_096)
    TableDialects::MINIMAX.default_max_tokens("some-unknown-model").should eq(4_096)
    TableDialects::MOONSHOT.default_max_tokens("some-unknown-model").should eq(4_096)
    TableDialects::XIAOMIMIMO.default_max_tokens("some-unknown-model").should eq(4_096)
  end

  it "normalizes a base URL that already names the endpoint" do
    [
      "https://example.invalid/v1/messages",
      "https://example.invalid/messages",
      "https://example.invalid/v1",
      "https://example.invalid/",
    ].each do |pasted|
      TableWire.normalize_base_url(pasted).should eq("https://example.invalid")
    end
    # A base URL that names no endpoint is left alone beyond its trailing slash.
    TableWire.normalize_base_url("https://example.invalid/anthropic").should eq("https://example.invalid/anthropic")
  end
end
