require "../../spec_helper"

# The credential sweep, Copilot's family — the sweep's last holders (upstream
# #2546): a client never renders the session token it holds. `AnthropicKey` is
# the pattern — the value is a `Wire::Secret`, so every rendering of the client
# and its builder is the sentinel, while `access_token` still hands the token to
# the editor envelope and the wire's configuration. `OAuth::AuthContext` already
# held a `Wire::Secret` (`spec/crig/providers/oauth_context_redaction_spec.cr`).
describe "Copilot's credential never renders (upstream #2546)" do
  it "keeps a client's token out of every rendering, and still sends it" do
    token = "synthetic-copilot-access-token"
    client = Crig::Providers::Copilot::Client.new(token)

    client.access_token.should eq(token)
    client.secret.expose.should eq(token)
    client.config.api_key.expose.should eq(token)
    client.identity_headers["Authorization"].should eq("Bearer #{token}")
    client.inspect.should contain("[redacted]")
    client.inspect.should_not contain(token)
    client.to_s.should_not contain(token)
  end

  it "keeps a builder's token out of every rendering, and builds a client with it" do
    token = "synthetic-copilot-builder-token"
    builder = Crig::Providers::Copilot::Client.builder.access_token(token)

    builder.access_token.should eq(token)
    builder.secret.should eq(Crig::Wire::Secret.from(token))
    builder.inspect.should contain("[redacted]")
    builder.inspect.should_not contain(token)
    builder.to_s.should_not contain(token)

    client = builder.build
    client.access_token.should eq(token)
    client.identity_headers["Authorization"].should eq("Bearer #{token}")
  end

  it "still resolves the endpoint a token names, from a secret too" do
    token = "tid=1;proxy-ep=https://proxy.individual.githubcopilot.com"
    client = Crig::Providers::Copilot::Client.new(Crig::Wire::Secret.from(token))

    client.base_url.should eq("https://api.individual.githubcopilot.com")
    client.inspect.should_not contain(token)
  end

  it "takes an already-redacted secret from the builder as well" do
    token = "synthetic-copilot-secret-token"
    Crig::Providers::Copilot::Client.builder
      .access_token(Crig::Wire::Secret.from(token))
      .build.access_token.should eq(token)
  end
end
