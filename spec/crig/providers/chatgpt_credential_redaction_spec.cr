require "../../spec_helper"

# The credential sweep, ChatGPT's family — the sweep's last (upstream #2546): a
# client never renders the token it holds. `AnthropicKey` is the pattern — the
# value is a `Wire::Secret`, so every rendering of the client, its builder and
# its ext is the sentinel, while `access_token` still hands the token to the
# wire's configuration. `OAuth::AuthContext` already held a `Wire::Secret`
# (`spec/crig/providers/oauth_context_redaction_spec.cr`); these are the legacy
# holders around it.
describe "ChatGPT's credential never renders (upstream #2546)" do
  it "keeps a client's token out of every rendering, and still sends it" do
    token = "synthetic-chatgpt-access-token"
    client = Crig::Providers::ChatGPT::Client.new(token, "synthetic-account")

    client.access_token.should eq(token)
    client.secret.expose.should eq(token)
    client.config.api_key.expose.should eq(token)
    client.inspect.should contain("[redacted]")
    client.inspect.should_not contain(token)
    client.to_s.should_not contain(token)
    client.ext.inspect.should_not contain(token)
  end

  it "keeps a builder's token out of every rendering, and builds a client with it" do
    token = "synthetic-chatgpt-builder-token"
    builder = Crig::Providers::ChatGPT::Client.builder.access_token(token)

    builder.access_token.should eq(token)
    builder.secret.should eq(Crig::Wire::Secret.from(token))
    builder.inspect.should contain("[redacted]")
    builder.inspect.should_not contain(token)
    builder.to_s.should_not contain(token)

    client = builder.build
    client.access_token.should eq(token)
    client.config.api_key.expose.should eq(token)
  end

  it "takes an already-redacted secret" do
    token = "synthetic-chatgpt-secret-token"
    secret = Crig::Wire::Secret.from(token)

    Crig::Providers::ChatGPT::Client.new(secret).access_token.should eq(token)
    Crig::Providers::ChatGPT::Client.builder.access_token(secret).build.access_token.should eq(token)
  end
end
