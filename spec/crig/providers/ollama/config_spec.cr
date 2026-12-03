require "../../../spec_helper"

# An Ollama daemon's settings (upstream `providers/ollama/wire.rs::OllamaConfig`,
# #2538): serializable, the credential never written out, and both the address
# and the credential optional — a local daemon takes neither.
private alias ConfigUnderTest = Crig::Providers::Ollama::OllamaConfig

# Set `vars` for the block, then put the environment back.
private def ollama_with_env(vars : Hash(String, String?), &) : Nil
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

describe "an Ollama configuration" do
  it "starts as the local daemon, unauthenticated" do
    config = ConfigUnderTest.new

    config.base_url.should eq(Crig::Providers::Ollama::OLLAMA_API_BASE_URL)
    config.api_key.empty?.should be_true
  end

  it "reads both variables when they are set, and neither when they are not" do
    ollama_with_env({"OLLAMA_API_BASE_URL" => nil, "OLLAMA_API_KEY" => nil}) do
      local = ConfigUnderTest.from_env
      local.base_url.should eq(Crig::Providers::Ollama::OLLAMA_API_BASE_URL)
      local.api_key.empty?.should be_true
    end

    ollama_with_env({"OLLAMA_API_BASE_URL" => "http://daemon.test:11434/", "OLLAMA_API_KEY" => "tok-ollama"}) do
      proxied = ConfigUnderTest.from_env
      # The trailing slash is trimmed, as the address is joined with a path.
      proxied.base_url.should eq("http://daemon.test:11434")
      proxied.api_key.expose.should eq("tok-ollama")
    end
  end

  it "stores the address and never the credential" do
    config = ConfigUnderTest.new.with_api_key("tok-ollama").with_base_url("http://daemon.test")

    stored = JSON.parse(config.to_json)
    stored.as_h.keys.sort.should eq(%w[api_key base_url])
    stored["api_key"].as_s.should eq("[redacted]")
    stored["base_url"].as_s.should eq("http://daemon.test")
    config.to_json.should_not contain("tok-ollama")

    reloaded = ConfigUnderTest.from_json(config.to_json)
    reloaded.base_url.should eq("http://daemon.test")
    reloaded.api_key.empty?.should be_true

    # A host takes the credential back without rebuilding the address.
    reloaded.with_api_key("tok-live").api_key.expose.should eq("tok-live")
    reloaded.with_api_key("tok-live").base_url.should eq("http://daemon.test")
  end

  it "refuses a field this build does not model" do
    expect_raises(ArgumentError, /stream/) do
      ConfigUnderTest.from_json(%({"base_url":"http://daemon.test","api_key":"[redacted]","stream":true}))
    end
  end
end

describe "Ollama public environment adoption" do
  it "uses the optional daemon settings on the public client as on its wires" do
    ollama_with_env({"OLLAMA_API_BASE_URL" => nil, "OLLAMA_API_KEY" => nil}) do
      client = Crig::Providers::Ollama::Client.from_env
      client.base_url.should eq("http://localhost:11434")
      client.config.api_key.empty?.should be_true
    end
    ollama_with_env({"OLLAMA_API_BASE_URL" => "http://daemon.test/", "OLLAMA_API_KEY" => "proxy-key"}) do
      client = Crig::Providers::Ollama::Client.from_env
      client.base_url.should eq("http://daemon.test")
      client.config.api_key.expose.should eq("proxy-key")
    end
  end
end
