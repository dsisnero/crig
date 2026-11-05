require "../../spec_helper"

# The credential sweep, MiniMax's family (upstream #2546): a client never renders
# the credential it holds. `AnthropicKey` is the pattern — the value is a
# `Wire::Secret`, so every rendering of the client, its builder and its
# ext is the sentinel, while the `api_key` accessor still hands the token over.
#
# MiniMax spells two clients: the OpenAI-compatible one (whose `api_key` reaches
# the bearer header) and the Anthropic-compatible one, which delegates to
# `Anthropic::Client` and therefore already holds an `AnthropicKey`. These are
# the port's rendering cells for the family's own holders.
describe "MiniMax's credential never renders (upstream #2546)" do
  it "keeps the OpenAI-compatible client's key out of every rendering, and still sends it" do
    key = "synthetic-minimax-api-key"
    client = Crig::Providers::MiniMax::Client.new(key)

    client.api_key.should eq(key)
    client.secret.expose.should eq(key)
    client.inspect.should contain("[redacted]")
    client.inspect.should_not contain(key)
    client.to_s.should_not contain(key)
  end

  it "keeps the OpenAI-compatible builder's key out of every rendering" do
    key = "synthetic-minimax-builder-key"
    builder = Crig::Providers::MiniMax::Client.builder.api_key(key)

    builder.inspect.should_not contain(key)
    builder.to_s.should_not contain(key)
    builder.build.api_key.should eq(key)
  end

  it "keeps the Anthropic-compatible builder's key out of every rendering" do
    key = "synthetic-minimax-anthropic-key"
    builder = Crig::Providers::MiniMax::AnthropicClientBuilder.new(key)

    builder.api_key.should eq(key)
    builder.secret.expose.should eq(key)
    builder.inspect.should contain("[redacted]")
    builder.inspect.should_not contain(key)
    builder.to_s.should_not contain(key)

    client = builder.build
    client.inspect.should_not contain(key)
    client.to_s.should_not contain(key)
    client.inner.api_key.token.should eq(key)
  end

  it "takes an already-redacted secret" do
    key = "synthetic-minimax-secret-key"
    secret = Crig::Wire::Secret.from(key)

    Crig::Providers::MiniMax::Client.new(secret).api_key.should eq(key)
    Crig::Providers::MiniMax::Client.builder.api_key(secret).build.api_key.should eq(key)
    Crig::Providers::MiniMax::AnthropicClientBuilder.new(secret).build.inner.api_key.token.should eq(key)
  end
end
