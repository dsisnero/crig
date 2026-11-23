require "../../../spec_helper"

# Gemini's storable configuration (upstream `GeminiConfig`,
# `providers/gemini/mod.rs`, #2546): the credential is a `Wire::Secret`, so a
# config a host persists carries the sentinel and reloads with no key. Ported
# from `providers/gemini/tests.rs`'s `a_serialized_config_carries_no_key_material`
# — the `a_config_reloads_without_its_credential` property plus the exact stored
# shape — and restated on the legacy client for the reloaded-sends-no-sentinel
# leg, because the port's Gemini wires are not serializable yet.
private def gemini_with_env(vars : Hash(String, String?), &) : Nil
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

describe Crig::Providers::Gemini::GeminiConfig do
  it "carries the credential and the API root" do
    config = Crig::Providers::Gemini::GeminiConfig.new("AIzaSyNOTAREALKEY-0123456789")

    config.api_key.expose.should eq("AIzaSyNOTAREALKEY-0123456789")
    config.api_key.empty?.should be_false
    config.base_url.should eq(Crig::Providers::Gemini::GEMINI_API_BASE_URL)
  end

  # upstream `a_serialized_config_carries_no_key_material`
  it "a serialized config carries no key material" do
    key = "AIzaSyNOTAREALKEY-0123456789"
    config = Crig::Providers::Gemini::GeminiConfig.new(key)

    # The exact stored shape, as upstream asserts it: the sentinel and the root,
    # nothing else.
    config.to_json.should eq(
      %({"api_key":"[redacted]","base_url":"#{Crig::Providers::Gemini::GEMINI_API_BASE_URL}"})
    )
    config.inspect.should_not contain(key)

    reloaded = Crig::Providers::Gemini::GeminiConfig.from_json(config.to_json)
    reloaded.api_key.empty?.should be_true
    reloaded.api_key.should eq(Crig::Wire::Secret.new)
    reloaded.base_url.should eq(config.base_url)
  end

  it "reads GEMINI_API_KEY and requires it" do
    gemini_with_env({"GEMINI_API_KEY" => "gemini-env-key"}) do
      Crig::Providers::Gemini::GeminiConfig.from_env.api_key.expose.should eq("gemini-env-key")
    end

    gemini_with_env({"GEMINI_API_KEY" => nil}) do
      # The refusal is the client's structured environment error, so a
      # present-but-not-Unicode value fails the same way as an absent one.
      error = expect_raises(Crig::Client::ProviderClientError) do
        Crig::Providers::Gemini::GeminiConfig.from_env
      end
      error.kind.environment_variable?.should be_true
      error.var_name.should eq("GEMINI_API_KEY")
    end
  end

  it "builds a GenerateContent URI with the key after any path query" do
    config = Crig::Providers::Gemini::GeminiConfig.new("gemini-uri-key")

    config.uri("/v1beta/models/gemini-2.5-flash:generateContent").should eq(
      "#{Crig::Providers::Gemini::GEMINI_API_BASE_URL}/v1beta/models/gemini-2.5-flash:generateContent?key=gemini-uri-key"
    )
    config.uri("v1beta/models?alt=json").should eq(
      "#{Crig::Providers::Gemini::GEMINI_API_BASE_URL}/v1beta/models?alt=json&key=gemini-uri-key"
    )
  end

  it "trims a trailing slash from the API root a caller supplies" do
    config = Crig::Providers::Gemini::GeminiConfig.new("gemini-uri-key")
      .with_base_url("https://proxy.example.com/gemini/")

    config.base_url.should eq("https://proxy.example.com/gemini/")
    config.uri("/v1beta/models").should eq("https://proxy.example.com/gemini/v1beta/models?key=gemini-uri-key")
  end

  it "builds an interactions URI with no key" do
    config = Crig::Providers::Gemini::GeminiConfig.new("gemini-uri-key")

    config.interactions_uri("/v1beta/interactions").should eq(
      "#{Crig::Providers::Gemini::GEMINI_API_BASE_URL}/v1beta/interactions"
    )
    config.interactions_uri("/v1beta/interactions").should_not contain("gemini-uri-key")
  end
end

describe "Gemini's client and its configuration" do
  it "states a client's settings as a storable configuration" do
    key = "gemini-client-key"
    client = Crig::Providers::Gemini::Client.new(key)
    config = client.config

    config.api_key.expose.should eq(key)
    config.base_url.should eq(client.base_url)
    config.to_json.should_not contain(key)
  end

  it "builds a client from a configuration" do
    client = Crig::Providers::Gemini::Client.from_config(
      Crig::Providers::Gemini::GeminiConfig.new("gemini-config-key")
    )

    client.ext.api_key.should eq("gemini-config-key")
    client.build_uri("/v1beta/models").should contain("key=gemini-config-key")
  end

  it "sends no credential sentinel from a reloaded configuration" do
    key = "gemini-wire-key"
    reloaded = Crig::Providers::Gemini::GeminiConfig.from_json(
      Crig::Providers::Gemini::GeminiConfig.new(key).to_json
    )
    client = Crig::Providers::Gemini::Client.from_config(reloaded)

    client.build_uri("/v1beta/models").should_not contain("redacted")
    client.build_uri("/v1beta/models").should eq(
      "#{Crig::Providers::Gemini::GEMINI_API_BASE_URL}/v1beta/models?key="
    )
  end
end
