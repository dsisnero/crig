require "../../../spec_helper"

# The OpenAI-shaped provider configuration (ported from
# `providers/openai/wire/tests.rs` and the openai legs of
# `wire/secret/tests.rs`, upstream #2538): what a host may store, which
# endpoint "a completion" means, how the dialect sends its credential, and
# where a dialect's paths resolve.
#
# The ported wires are not themselves serializable, so the storage cells reload
# a configuration and rebuild the wire from it. The entry-point cells read the
# route the wire actually encodes, not the configuration field.
private alias CfgDialects = Crig::Providers::OpenAI::Wire::Dialects
private alias CfgRoute = Crig::Providers::OpenAI::Wire::Route
private alias CfgAuth = Crig::Providers::OpenAI::Wire::Auth
private alias CfgSubRoute = Crig::Providers::OpenAI::Wire::SubRoute
private alias CfgConfig = Crig::Providers::OpenAI::OpenAIConfig
private alias CfgChatWire = Crig::Providers::OpenAI::Wire::Chat::ChatWire
private alias CfgResponsesWire = Crig::Providers::OpenAI::Responses
private alias CfgWire = Crig::Providers::OpenAI::Wire::OpenAiWire

# The endpoint route a wire's encoded request declares.
private def cfg_route_of(wire : CfgWire) : String?
  wire.encode(openai_config_probe_request, Crig::Wire::Mode::Unary).route
end

# Run `body` with `vars` set (or deleted when the value is nil), restoring the
# previous environment afterwards.
private def cfg_with_env(vars : Hash(String, String?), &) : Nil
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

describe "the OpenAI provider configuration (v0.43)" do
  it "rejects a stored field it does not model" do
    json = CfgConfig.new("sk-secret").to_json
    stored = JSON.parse(json).as_h
    stored["temperature"] = JSON.parse("0.2")

    error = expect_raises(ArgumentError) do
      CfgConfig.from_json(stored.to_json)
    end
    error.message.to_s.should contain("temperature")
  end

  it "reads a gateway's variables off its dialect" do
    cfg_with_env(
      {
        "CHATGPT_ACCESS_TOKEN"         => "tok-env",
        "CHATGPT_ACCOUNT_ID"           => "acct-env",
        "CHATGPT_ORIGINATOR"           => "openai/codex_cli",
        "CHATGPT_USER_AGENT"           => "codex_cli/1.0",
        "CHATGPT_API_BASE"             => nil,
        "OPENAI_CHATGPT_API_BASE"      => "https://gateway.example/codex",
        "CHATGPT_DEFAULT_INSTRUCTIONS" => "Be terse.",
      },
    ) do
      config = CfgConfig.from_env_with(CfgDialects::CHATGPT)
      config.dialect.should eq(CfgDialects::CHATGPT)
      config.api_key.expose.should eq("tok-env")
      config.base_url.should eq("https://gateway.example/codex")
      config.account_id.should eq("acct-env")
      config.instructions.should eq("Be terse.")
      config.identity.should eq(
        Crig::Providers::OpenAI::Wire::CallerIdentity.new("openai/codex_cli", "codex_cli/1.0")
      )
    end
  end

  it "requires Azure's api-version and reads its optional speech version" do
    cfg_with_env(
      {
        "AZURE_API_KEY"           => "azure-key",
        "AZURE_TOKEN"             => nil,
        "AZURE_ENDPOINT"          => nil,
        "AZURE_API_VERSION"       => nil,
        "AZURE_AUDIO_API_VERSION" => nil,
      },
    ) do
      error = expect_raises(Crig::Client::ProviderClientError) do
        CfgConfig.from_env_with(CfgDialects::AZURE)
      end
      error.message.to_s.should contain("AZURE_API_VERSION")
    end

    cfg_with_env({"AZURE_API_KEY" => "azure-key", "AZURE_API_VERSION" => "2025-01-01"}) do
      config = CfgConfig.from_env_with(CfgDialects::AZURE)
      config.api_version.should eq("2025-01-01")
      config.audio_api_version.should eq(CfgDialects::AZURE_DEFAULT_AUDIO_API_VERSION)
    end
  end

  it "carries no key material when serialized" do
    openai_config_reloads_without_its_credential(CfgConfig.new("sk-secret"), "sk-secret")

    # And neither do the wires built from it, which is what a host stores: on
    # either completion endpoint, rebuilt from the stored configuration.
    openai_config_wire_sends_no_sentinel(
      CfgConfig.new("sk-secret"),
      "sk-secret",
    ) { |config| config.completion("gpt-5.2") }
    openai_config_wire_sends_no_sentinel(
      CfgConfig.new("sk-secret").with_route(CfgRoute::Chat),
      "sk-secret",
    ) { |config| config.completion("gpt-5.2") }
  end

  it "round-trips a gateway configuration without its credential" do
    chatgpt = CfgDialects::CHATGPT
    config = CfgConfig.with_key(chatgpt, "tok-secret").with_account_id("acct-1")
    config.instructions.should eq(chatgpt.quirks.default_instructions)
    config.identity.should_not be_nil

    json = config.to_json
    json.includes?("tok-secret").should be_false
    restored = CfgConfig.from_json(json)
    restored.dialect.should eq(chatgpt)
    restored.account_id.should eq("acct-1")
    restored.instructions.should eq(config.instructions)
    restored.identity.should eq(config.identity)
    restored.api_key.empty?.should be_true

    # The wire the reloaded configuration rebuilds is the same wire: the same
    # instruction placement and the same provider.
    wire = config.responses("gpt-5.4")
    rebuilt = restored.responses("gpt-5.4")
    rebuilt.system_instructions.should eq(wire.system_instructions)
    # The wire holds the whole configuration, so a reloaded one is the same
    # wire: the same dialect (and therefore provider name), contract and
    # instructions.
    rebuilt.provider.dialect.name.should eq("chatgpt")
    # Everything but the credential the reloaded configuration no longer carries.
    rebuilt.provider.base_url.should eq(wire.provider.base_url)
    rebuilt.provider.instructions.should eq(wire.provider.instructions)
    rebuilt.provider.api_key.empty?.should be_true
    rebuilt.contract.should eq(Crig::Providers::OpenAI::Wire::ResponsesContract::Codex)
    rebuilt.contract.should eq(Crig::Providers::OpenAI::Wire::ResponsesContract::Codex)
  end

  it "selects the dialect's completion route and rebuilds it from storage" do
    openai = CfgConfig.new("sk-secret").completion("gpt-5.2")
    groq = CfgConfig.with_key(CfgDialects::GROQ, "gsk-secret").completion("llama-3.3-70b-versatile")
    openai.route.should eq(CfgRoute::Responses)
    groq.route.should eq(CfgRoute::Chat)
    cfg_route_of(openai).should eq("/responses")
    cfg_route_of(groq).should eq("/chat/completions")

    config = CfgConfig.with_key(CfgDialects::GROQ, "gsk-secret")
    restored = CfgConfig.from_json(config.to_json)
    rebuilt = restored.completion("llama-3.3-70b-versatile")
    rebuilt.route.should eq(CfgRoute::Chat)
    rebuilt.wire.is_a?(CfgChatWire).should be_true
    rebuilt.describe.model.should eq("llama-3.3-70b-versatile")
    rebuilt.describe.name.should eq("groq")
  end

  it "lets a configured route override the dialect's and round-trips it" do
    on_chat = CfgConfig.new("sk-secret").with_route(CfgRoute::Chat)
    on_responses = CfgConfig.with_key(CfgDialects::GROQ, "gsk-secret").with_route(CfgRoute::Responses)
    on_chat.completion_route.should eq(CfgRoute::Chat)
    on_responses.completion_route.should eq(CfgRoute::Responses)
    cfg_route_of(on_chat.completion("gpt-5.2")).should eq("/chat/completions")
    cfg_route_of(on_responses.completion("llama")).should eq("/responses")

    restored = CfgConfig.from_json(on_chat.to_json)
    restored.completion_route.should eq(CfgRoute::Chat)
    restored.completion("gpt-5.2").route.should eq(CfgRoute::Chat)

    # Without an override, the stored form names no route at all.
    CfgConfig.new("sk-secret").to_json.includes?("route").should be_false
  end

  it "routes an Azure deployment and its api-version through the URL" do
    azure = CfgConfig.with_key(CfgDialects::AZURE, "k")
      .with_base_url("https://example.openai.azure.com")
      .with_api_version("2024-10-21")
    azure.uri("/chat/completions", "my-deployment").should eq(
      "https://example.openai.azure.com/openai/deployments/my-deployment/chat/completions?api-version=2024-10-21"
    )

    CfgConfig.new("k").uri("/chat/completions").should eq(
      "https://api.openai.com/v1/chat/completions"
    )
  end

  it "sends the credential in the header the dialect names" do
    openai = CfgConfig.new("sk-test")
    openai.authenticate["Authorization"].should eq("Bearer sk-test")

    azure = CfgConfig.with_key(CfgDialects::AZURE, "azure-key")
    azure.authenticate["api-key"].should eq("azure-key")
    azure.authenticate.has_key?("Authorization").should be_false

    keyless = CfgConfig.with_key(CfgDialects::LLAMACPP, "")
    keyless.authenticate.has_key?("Authorization").should be_false,
      "`llama-server` rejects a request carrying a key it was not started with"
    keyed = CfgConfig.with_key(CfgDialects::LLAMACPP, "local")
    keyed.authenticate["Authorization"].should eq("Bearer local")
  end

  it "accepts either Azure credential under its own header" do
    # The dialect names the alternative, which is what `from_env_with` reads
    # when the primary variable is unset.
    alternative = CfgDialects::AZURE.alternate_auth
    alternative.should_not be_nil
    alternative = alternative.as(Crig::Providers::OpenAI::Wire::AuthAlternative)
    alternative.api_key_env.should eq("AZURE_TOKEN")
    alternative.auth.should eq(CfgAuth::Bearer)
    CfgDialects::AZURE.api_key_env.should eq("AZURE_API_KEY")

    keyed = CfgConfig.with_key(CfgDialects::AZURE, "account-key")
    keyed.authenticate["api-key"].should eq("account-key")
    keyed.authenticate.has_key?("Authorization").should be_false

    token = CfgConfig.with_alternate_key(CfgDialects::AZURE, "entra-token")
    token.authenticate["Authorization"].should eq("Bearer entra-token")
    token.authenticate.has_key?("api-key").should be_false,
      "an Entra token is not an account key"
  end

  # Divergence: upstream's cell encodes a `verify` wire and expects the encode
  # to fail, because its `Verify` operation is ported. That operation is not
  # ported here (Phase 2's non-completion operations are pending), so the fact
  # the cell protects — a dialect with no token-free check says so instead of
  # inventing an endpoint — is asserted on the configuration instead.
  it "does not invent a verify endpoint for a dialect that has none" do
    perplexity = CfgConfig.with_key(CfgDialects::PERPLEXITY, "k")
    perplexity.verify?.should be_false
    perplexity.verify_uri.should be_nil
    perplexity.dialect.quirks.verify_path.empty?.should be_true

    openai = CfgConfig.new("k")
    openai.verify?.should be_true
    openai.verify_uri.should eq("https://api.openai.com/v1/models")
  end

  it "decides the model and the routes from the Hugging Face sub-route" do
    CfgSubRoute.fireworks.model_identifier("llama-3.3-70b").should eq(
      "accounts/fireworks/models/llama-3.3-70b"
    )
    # Idempotent: the rewrite runs on the resolved request model, so an
    # already-qualified per-request override must not be prefixed twice.
    CfgSubRoute.fireworks.model_identifier("accounts/fireworks/models/llama-3.3-70b").should eq(
      "accounts/fireworks/models/llama-3.3-70b"
    )
    CfgSubRoute.together.model_identifier("llama-3.3-70b").should eq("llama-3.3-70b")

    # The slugs the router routes by.
    CfgSubRoute.hf_inference.slug.should eq("hf-inference/models")
    CfgSubRoute.fireworks.slug.should eq("fireworks-ai")
    CfgSubRoute.custom("my-route").slug.should eq("my-route")

    # Nil behaves as the router's own default, which is the only sub-provider
    # that serves the model-routed endpoints.
    default = CfgConfig.with_key(CfgDialects::HUGGINGFACE, "hf")
    default.modality_uri("transcription", "/audio/transcriptions", "openai/whisper-large-v3").should eq(
      "https://router.huggingface.co/openai/whisper-large-v3"
    )

    routed = default.with_sub_route(CfgSubRoute.together)
    error = expect_raises(Crig::Client::ProviderClientError) do
      routed.modality_uri("transcription", "/audio/transcriptions", "whisper")
    end
    error.message.should eq("transcription endpoint is not supported yet for together")
    expect_raises(Crig::Client::ProviderClientError) do
      routed.modality_uri("image generation", "/images/generations", "sd")
    end

    # A dialect that does not route keeps its fixed path.
    CfgConfig.new("k").modality_uri("transcription", "/audio/transcriptions", "whisper-1").should eq(
      "https://api.openai.com/v1/audio/transcriptions"
    )
  end

  # Divergence: upstream's cell encodes a `rerank` wire; that operation is not
  # ported, so the dialect fact the cell protects is asserted directly.
  it "reranks only where a dialect names a rerank path" do
    CfgConfig.new("k").rerank?.should be_false
    CfgConfig.new("k").rerank_path.should be_nil

    llamacpp = CfgConfig.with_key(CfgDialects::LLAMACPP, "")
    llamacpp.rerank?.should be_true
    llamacpp.rerank_path.should eq("/rerank")
  end
end
