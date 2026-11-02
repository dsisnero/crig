require "../../../../spec_helper"

# The registered dialect table (ported from `providers/openai/wire/tests.rs`,
# upstream #2538). A dialect is an identity, so its stored form is its name: a
# host storing a wire cannot reconstitute a dialect with somebody else's base
# URL, and an unknown name is an error rather than a silent default.
#
# Every dialect's listing and credential-check URL is pinned against the paths
# the recorded fixtures under `crates/rig-cassette/fixtures/cassettes/<provider>`
# show. That audit is what caught `llama-server`'s unversioned operational
# routes (`verify_path: "/props"` must not resolve to `/v1/props`), so the
# paths are pinned here rather than re-derived.
private alias TableDialects = Crig::Providers::OpenAI::Wire::Dialects
private alias TableDialect = Crig::Providers::OpenAI::Wire::Dialect
private alias TableConfig = Crig::Providers::OpenAI::OpenAIConfig

describe "the OpenAI dialect table (v0.43)" do
  it "round-trips a dialect through its name" do
    groq = TableDialects::GROQ
    json = groq.to_json
    json.should eq(%("groq"))
    TableDialect.from_json(json).should eq(groq)

    # Through a whole configuration, which is how it actually travels.
    config = TableConfig.with_key(TableDialects::MISTRAL, "k")
    restored = TableConfig.from_json(config.to_json)
    restored.dialect.should eq(TableDialects::MISTRAL)
    restored.base_url.should eq(TableDialects::MISTRAL.base_url)
  end

  it "rejects an unknown dialect name" do
    error = expect_raises(Crig::Providers::OpenAI::Wire::DialectError) do
      TableDialect.from_json(%("not-a-provider"))
    end
    error.message.to_s.should contain("not-a-provider")
  end

  it "refuses to persist a modified dialect by name" do
    error = expect_raises(Crig::Providers::OpenAI::Wire::DialectError) do
      TableDialects::ZAI_CODING.to_json
    end
    error.message.to_s.should contain("cannot be persisted by name")
  end

  it "reaches every dialect by name" do
    TableDialects.all.each do |dialect|
      TableDialects.by_name(dialect.name).should eq(dialect),
        "#{dialect.name} is missing from the lookup table"
    end
  end

  it "matches every dialect's listing and verify URL to the recorded paths" do
    # (dialect, models URL, verify URL or nil when the dialect offers no
    # token-free check)
    expected = [
      {TableDialects::OPENAI, "https://api.openai.com/v1/models", "https://api.openai.com/v1/models"},
      {TableDialects::DEEPSEEK, "https://api.deepseek.com/models", "https://api.deepseek.com/user/balance"},
      {TableDialects::GROQ, "https://api.groq.com/openai/v1/models", "https://api.groq.com/openai/v1/models"},
      {TableDialects::MISTRAL, "https://api.mistral.ai/v1/models", "https://api.mistral.ai/v1/models"},
      {TableDialects::OPENROUTER, "https://openrouter.ai/api/v1/models", "https://openrouter.ai/api/v1/key"},
      {TableDialects::VENICE, "https://api.venice.ai/api/v1/models", "https://api.venice.ai/api/v1/models"},
      # The one that was wrong: `/props` is a root route on `llama-server`,
      # while `/models` is versioned.
      {TableDialects::LLAMACPP, "http://localhost:8080/v1/models", "http://localhost:8080/props"},
      {TableDialects::MIRA, "https://api.mira.network/v1/models", "https://api.mira.network/user-credits"},
      {TableDialects::HUGGINGFACE, "https://router.huggingface.co/models", "https://router.huggingface.co/api/whoami-v2"},
      {TableDialects::TOGETHER, "https://api.together.xyz/v1/models", "https://api.together.xyz/models"},
      {TableDialects::PERPLEXITY, "https://api.perplexity.ai/models", nil},
      {TableDialects::XAI, "https://api.x.ai/v1/models", "https://api.x.ai/v1/api-key"},
    ]

    expected.each do |dialect, models, verify|
      config = TableConfig.with_key(dialect, "k")
      config.uri(dialect.quirks.models_path).should eq(models),
        "#{dialect.name} model-listing URL"
      if verify
        config.uri(dialect.quirks.verify_path).should eq(verify),
          "#{dialect.name} verify URL"
      else
        dialect.quirks.verify_path.empty?.should be_true,
          "#{dialect.name} has no token-free credential check"
      end
    end
  end

  it "serves llama-server's operational routes unversioned" do
    config = TableConfig.with_key(TableDialects::LLAMACPP, "")
    TableDialects::LLAMACPP.quirks.root_relative_routes.each do |route|
      config.uri(route).should eq("http://localhost:8080#{route}"), "#{route} is a root route"
    end

    # Everything else keeps the `/v1` the base URL carries.
    config.uri("/chat/completions").should eq("http://localhost:8080/v1/chat/completions")
    config.uri("/rerank").should eq("http://localhost:8080/v1/rerank")

    # And no other dialect has any.
    TableDialects.all.each do |dialect|
      next if dialect.name == "llamacpp"

      dialect.quirks.root_relative_routes.empty?.should be_true,
        "#{dialect.name} declares root routes it never had"
    end
  end
end
