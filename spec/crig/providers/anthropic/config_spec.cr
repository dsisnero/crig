require "../../../spec_helper"

# Anthropic's storable configuration (upstream `AnthropicConfig`,
# `providers/anthropic/wire.rs`, #2546, #2548): the credential as a
# `Wire::Secret`, the API root, the version and betas, and the Messages-format
# dialect — serializable, with the credential never written out and a reload
# reporting *no* credential rather than the sentinel.
#
# Cells ported from `providers/anthropic/wire/tests.rs`'s
# `a_serialized_provider_never_carries_its_key` (the
# `a_config_reloads_without_its_credential` property). The wire half of that
# cell — the `Messages` wire a configuration builds — arrives with the Messages
# wire; the client leg stands in for it until then.
private alias CfgConfig = Crig::Providers::Anthropic::AnthropicConfig
private alias CfgDialects = Crig::Providers::Anthropic::Wire::Dialects

private def anthropic_with_env(vars : Hash(String, String?), &) : Nil
  previous = {} of String => String?
  vars.each_key { |name| previous[name] = ENV[name]? }
  vars.each do |name, value|
    if value
      ENV[name] = value
    else
      ENV.delete(name)
    end
  end
  begin
    yield
  ensure
    previous.each do |name, value|
      if value
        ENV[name] = value
      else
        ENV.delete(name)
      end
    end
  end
end

# Every header one request would carry, as one searchable string.
private def anthropic_config_envelope(config : CfgConfig) : String
  config.headers.map { |name, value| "#{name}: #{value}" }.join("\n")
end

describe Crig::Providers::Anthropic::AnthropicConfig do
  it "carries the credential, the root, the version and the dialect" do
    config = CfgConfig.new("sk-live-do-not-leak")

    config.api_key.expose.should eq("sk-live-do-not-leak")
    config.base_url.should eq(Crig::Providers::Anthropic::ANTHROPIC_API_BASE_URL)
    config.version.should eq(Crig::Providers::Anthropic::ANTHROPIC_VERSION_LATEST)
    config.betas.should be_empty
    config.dialect.should eq(CfgDialects::ANTHROPIC)
  end

  # upstream `a_serialized_provider_never_carries_its_key`
  it "a serialized provider never carries its key" do
    key = "sk-live-do-not-leak"
    config = CfgConfig.new(key).with_beta("prompt-caching-2024-07-31")

    json = config.to_json
    json.should contain(Crig::Wire::Secret::REDACTED)
    json.should_not contain(key)
    json.should contain(%("dialect":"anthropic"))
    config.inspect.should_not contain(key)

    reloaded = CfgConfig.from_json(json)
    reloaded.api_key.empty?.should be_true
    reloaded.api_key.should eq(Crig::Wire::Secret.new)
    reloaded.base_url.should eq(config.base_url)
    reloaded.version.should eq(config.version)
    reloaded.betas.should eq(["prompt-caching-2024-07-31"])
    reloaded.dialect.should eq(CfgDialects::ANTHROPIC)
    # The sentinel is not a credential, so a reloaded provider sends none of it.
    anthropic_config_envelope(reloaded).should_not contain("redacted")
  end

  # Upstream #2691: the Messages constructor now mirrors `OpenAIConfig::with_key`
  # — the dialect first, then the credential — so both families build a provider
  # from a dialect the same way.
  it "builds a provider from a dialect and a key, dialect first" do
    config = CfgConfig.with_key(CfgDialects::MINIMAX, "gateway-key")

    config.dialect.should eq(CfgDialects::MINIMAX)
    config.base_url.should eq(CfgDialects::MINIMAX.base_url)
    config.api_key.expose.should eq("gateway-key")
    # Anthropic itself is the same call with its own dialect.
    CfgConfig.with_key(CfgDialects::ANTHROPIC, "k").base_url
      .should eq(CfgConfig.new("k").base_url)
  end

  it "stores its dialect by name and refuses a name this build does not know" do
    config = CfgConfig.with_key(CfgDialects::MINIMAX, "gateway-key")
    CfgConfig.from_json(config.to_json).dialect.should eq(CfgDialects::MINIMAX)

    expect_raises(Crig::Providers::Anthropic::Wire::DialectError) do
      CfgConfig.from_json(%({"api_key":"[redacted]","base_url":"https://x.invalid","version":"2023-06-01","betas":[],"dialect":"not-a-provider"}))
    end
  end

  it "rejects a field this build does not model" do
    error = expect_raises(ArgumentError) do
      CfgConfig.from_json(%({"api_key":"k","base_url":"https://x.invalid","version":"v","betas":[],"dialect":"anthropic","stream":true}))
    end
    error.message.to_s.should contain("stream")
  end

  it "reads ANTHROPIC_API_KEY and its documented base-URL override" do
    anthropic_with_env({"ANTHROPIC_API_KEY" => "anthropic-env-key", "ANTHROPIC_BASE_URL" => nil}) do
      config = CfgConfig.from_env
      config.api_key.expose.should eq("anthropic-env-key")
      config.base_url.should eq(Crig::Providers::Anthropic::ANTHROPIC_API_BASE_URL)
    end

    anthropic_with_env(
      {"ANTHROPIC_API_KEY" => "anthropic-env-key", "ANTHROPIC_BASE_URL" => "https://proxy.example.com/anthropic/v1/messages"}
    ) do
      # A pasted endpoint is trimmed to the root.
      CfgConfig.from_env.base_url.should eq("https://proxy.example.com/anthropic")
    end

    anthropic_with_env({"ANTHROPIC_API_KEY" => nil}) do
      error = expect_raises(Crig::Client::ProviderClientError) do
        CfgConfig.from_env
      end
      error.kind.environment_variable?.should be_true
      error.var_name.should eq("ANTHROPIC_API_KEY")
    end
  end

  it "reads a gateway's own variables off its dialect" do
    anthropic_with_env(
      {"MINIMAX_API_KEY" => "minimax-env-key", "MINIMAX_ANTHROPIC_API_BASE" => "https://proxy.example.com/minimax"}
    ) do
      config = CfgConfig.from_env_with(CfgDialects::MINIMAX)
      config.api_key.expose.should eq("minimax-env-key")
      config.base_url.should eq("https://proxy.example.com/minimax")
      config.dialect.should eq(CfgDialects::MINIMAX)
    end
  end

  it "pins the version and requests betas, joined when there are several" do
    config = CfgConfig.new("sk-key").with_version("2024-01-01").with_beta("a").with_beta("b")

    config.version.should eq("2024-01-01")
    config.betas.should eq(["a", "b"])
    headers = config.headers
    headers["x-api-key"].should eq("sk-key")
    headers["anthropic-version"].should eq("2024-01-01")
    headers["anthropic-beta"].should eq("a,b")

    # No beta configured is no beta header at all.
    CfgConfig.new("sk-key").headers.has_key?("anthropic-beta").should be_false
  end

  it "normalizes a base URL that already names the endpoint" do
    [
      "https://example.invalid/v1/messages",
      "https://example.invalid/messages",
      "https://example.invalid/v1",
      "https://example.invalid/",
    ].each do |pasted|
      CfgConfig.new("sk-key").with_base_url(pasted).base_url.should eq("https://example.invalid")
    end
  end
  it "builds its own wires from a stored configuration" do
    config = CfgConfig.with_key(CfgDialects::MINIMAX, "gateway-key")
    wire = config.completion("MiniMax-M2.7")

    wire.provider.should eq(config)
    wire.model.should eq("MiniMax-M2.7")
    wire.describe.name.should eq("minimax")
    # A gateway documents one ceiling, so the wire defaults to it.
    wire.default_max_tokens.should eq(4_096)

    # Anthropic's own models take the published limit instead.
    CfgConfig.new("sk-key").completion("claude-haiku-4-5").default_max_tokens.should eq(64_000)

    verify = config.verify
    verify.provider.should eq(config)
    verify.describe.name.should eq("minimax")
  end
end

describe "Anthropic's client and its configuration" do
  it "states a client's settings as a storable configuration" do
    key = "sk-client-key"
    client = Crig::Providers::Anthropic::Client.builder
      .api_key(key)
      .anthropic_version("2024-01-01")
      .anthropic_beta("a")
      .build

    config = client.config
    config.api_key.expose.should eq(key)
    config.base_url.should eq(client.base_url)
    config.version.should eq("2024-01-01")
    config.betas.should eq(["a"])
    config.dialect.should eq(CfgDialects::ANTHROPIC)
    config.to_json.should_not contain(key)
  end

  it "builds a client from a configuration, and sends no sentinel from a reloaded one" do
    key = "sk-config-key"
    reloaded = CfgConfig.from_json(CfgConfig.new(key).with_beta("a").to_json)

    client = Crig::Providers::Anthropic::Client.from_config(reloaded)
    client.base_url.should eq(reloaded.base_url)
    client.anthropic_version.should eq(reloaded.version)
    client.anthropic_betas.should eq(["a"])
    client.messages_headers["x-api-key"].should_not contain("redacted")
    client.messages_headers["x-api-key"].should eq("")
  end
end
