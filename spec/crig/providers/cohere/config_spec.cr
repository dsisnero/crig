require "../../../spec_helper"

# Cohere's storable configuration (upstream `providers/cohere/wire.rs`'s
# `CohereConfig`, #2546): the credential is a `Wire::Secret`, so a config a host
# persists carries the sentinel and reloads with *no* key — the sentinel is not
# a credential, and a reloaded client must never send it as one. Ported from
# `wire/secret/tests.rs`'s `a_config_reloads_without_its_credential` and the
# Cohere leg of `a_reloaded_wire_sends_no_credential_sentinel`, restated on the
# legacy client because the port's Cohere wires are not built yet.
private def cohere_with_env(vars : Hash(String, String?), &) : Nil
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

describe Crig::Providers::Cohere::CohereConfig do
  it "carries the credential and the API root" do
    config = Crig::Providers::Cohere::CohereConfig.new("cohere-test-key")

    config.api_key.expose.should eq("cohere-test-key")
    config.api_key.empty?.should be_false
    config.base_url.should eq(Crig::Providers::Cohere::COHERE_API_BASE_URL)
  end

  # upstream `a_serialized_config_carries_no_key_material`
  it "a config reloads without its credential" do
    key = "cohere-test-key"
    config = Crig::Providers::Cohere::CohereConfig.new(key)

    json = config.to_json
    json.should contain(Crig::Wire::Secret::REDACTED)
    json.should_not contain(key)
    config.inspect.should_not contain(key)

    reloaded = Crig::Providers::Cohere::CohereConfig.from_json(json)
    reloaded.api_key.empty?.should be_true
    reloaded.api_key.should eq(Crig::Wire::Secret.new)
    reloaded.base_url.should eq(config.base_url)
  end

  it "can be re-supplied with a credential after a reload" do
    reloaded = Crig::Providers::Cohere::CohereConfig.from_json(
      Crig::Providers::Cohere::CohereConfig.new("cohere-first-key").to_json
    )
    rehydrated = reloaded.with_api_key("cohere-second-key")

    rehydrated.api_key.expose.should eq("cohere-second-key")
    rehydrated.to_json.should_not contain("cohere-second-key")
  end

  it "reads COHERE_API_KEY and requires it" do
    cohere_with_env({"COHERE_API_KEY" => "cohere-env-key"}) do
      config = Crig::Providers::Cohere::CohereConfig.from_env
      config.api_key.expose.should eq("cohere-env-key")
      config.base_url.should eq(Crig::Providers::Cohere::COHERE_API_BASE_URL)
    end

    cohere_with_env({"COHERE_API_KEY" => nil}) do
      error = expect_raises(Crig::Client::ProviderClientError) do
        Crig::Providers::Cohere::CohereConfig.from_env
      end
      error.kind.environment_variable?.should be_true
      error.var_name.should eq("COHERE_API_KEY")
    end
  end

  it "points its API root where a caller says, without a trailing slash" do
    config = Crig::Providers::Cohere::CohereConfig.new("cohere-test-key")
      .with_base_url("https://proxy.example.com/cohere/")

    config.base_url.should eq("https://proxy.example.com/cohere")
    config.api_key.expose.should eq("cohere-test-key")
  end

  it "authenticates a route request the way every Cohere route is" do
    request = Crig::Providers::Cohere::CohereConfig.new("cohere-route-key")
      .with_base_url("https://proxy.example.com/cohere")
      .post_request("/v2/chat")

    request.method.should eq("POST")
    request.resource.should eq("/cohere/v2/chat")
    request.headers["Content-Type"].should eq("application/json")
    request.headers["Authorization"].should eq("Bearer cohere-route-key")
  end
end

describe "Cohere's client and its configuration" do
  it "states a client's settings as a storable configuration" do
    key = "cohere-client-key"
    client = Crig::Providers::Cohere::Client.new(key)
    config = client.config

    config.api_key.expose.should eq(key)
    config.base_url.should eq(client.base_url)
    config.to_json.should_not contain(key)
    config.to_json.should contain(Crig::Wire::Secret::REDACTED)
  end

  it "sends the key a configuration carries" do
    client = Crig::Providers::Cohere::Client.from_config(
      Crig::Providers::Cohere::CohereConfig.new("cohere-config-key")
    )

    client.api_key.should eq("cohere-config-key")
    client.default_headers["authorization"].should eq("Bearer cohere-config-key")
  end

  it "sends no credential sentinel from a reloaded configuration" do
    key = "cohere-wire-key"
    reloaded = Crig::Providers::Cohere::CohereConfig.from_json(
      Crig::Providers::Cohere::CohereConfig.new(key).to_json
    )
    client = Crig::Providers::Cohere::Client.from_config(reloaded)

    client.default_headers["authorization"].should_not contain("redacted")
    client.default_headers["authorization"].should eq("Bearer ")
  end
end
