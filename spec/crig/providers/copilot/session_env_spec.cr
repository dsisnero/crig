require "../../../spec_helper"

private def with_copilot_session_env(values : Hash(String, String), &)
  names = %w[GITHUB_COPILOT_API_KEY COPILOT_API_KEY GITHUB_COPILOT_API_BASE COPILOT_BASE_URL GITHUB_TOKEN GITHUB_COPILOT_ACCESS_TOKEN GITHUB_COPILOT_TOKEN]
  previous = names.to_h { |name| {name, ENV[name]?} }
  names.each { |name| ENV.delete(name) }
  values.each { |name, value| ENV[name] = value }
  yield
ensure
  if previous
    previous.each do |name, value|
      if value
        ENV[name] = value
      else
        ENV.delete(name)
      end
    end
  end
end

describe "Copilot exchanged-session environment" do
  it "reads exchanged API keys in precedence order with the first nonblank base" do
    with_copilot_session_env({"GITHUB_COPILOT_API_KEY" => "primary", "COPILOT_API_KEY" => "alias", "GITHUB_COPILOT_API_BASE" => " ", "COPILOT_BASE_URL" => "https://api.individual.githubcopilot.com"}) do
      client = Crig::Providers::Copilot::Client.from_env
      client.access_token.should eq("primary")
      client.base_url.should eq("https://api.individual.githubcopilot.com")
    end
    with_copilot_session_env({"GITHUB_COPILOT_API_KEY" => " ", "COPILOT_API_KEY" => "alias"}) do
      Crig::Providers::Copilot::Client.from_env.access_token.should eq("alias")
    end
  end

  it "does not use GitHub OAuth credentials as exchanged session keys" do
    with_copilot_session_env({"GITHUB_TOKEN" => "oauth", "GITHUB_COPILOT_ACCESS_TOKEN" => "old", "GITHUB_COPILOT_TOKEN" => "old"}) do
      error = expect_raises(Crig::Client::ProviderClientError) { Crig::Providers::Copilot::Client.from_env }
      error.var_name.should eq("GITHUB_COPILOT_API_KEY")
    end
  end
  it "keeps an explicit default host above the host named by a session token" do
    token = "tid=1;proxy-ep=proxy.individual.githubcopilot.com"
    with_copilot_session_env({"GITHUB_COPILOT_API_KEY" => token, "GITHUB_COPILOT_API_BASE" => "https://api.githubcopilot.com"}) do
      Crig::Providers::Copilot::Client.from_env.base_url.should eq("https://api.githubcopilot.com")
    end
    Crig::Providers::Copilot::Client.new(token).base_url.should eq("https://api.individual.githubcopilot.com")
    Crig::Providers::Copilot::Client.new(token, "https://api.githubcopilot.com").base_url.should eq("https://api.githubcopilot.com")
  end
end
