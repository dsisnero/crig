require "../../../spec_helper"

# The credential sweep, Cohere's family (upstream #2546): a client never renders
# the credential it holds. `AnthropicKey` is the pattern — the value is a
# `Wire::Secret`, so every rendering of the client is the sentinel, while the
# `api_key` accessor the request reads still hands the token over.
#
# Cohere has no upstream wire of its own (upstream retired this client with the
# client collapse), so these are the port's rendering cells: the bearer header
# still reaches the request.
describe "Cohere's credential never renders (upstream #2546)" do
  it "keeps a client's key out of every rendering, and still sends it" do
    key = "synthetic-cohere-api-key"
    client = Crig::Providers::Cohere::Client.new(key)

    client.api_key.should eq(key)
    client.secret.expose.should eq(key)
    client.default_headers["authorization"].should eq("Bearer #{key}")
    client.inspect.should contain("[redacted]")
    client.inspect.should_not contain(key)
    client.to_s.should_not contain(key)
  end

  it "keeps a builder's key out of every rendering, and builds a client with it" do
    key = "synthetic-cohere-builder-key"
    builder = Crig::Providers::Cohere::Client.builder.api_key(key)

    builder.inspect.should_not contain(key)
    builder.to_s.should_not contain(key)

    client = builder.build
    client.api_key.should eq(key)
    client.default_headers["authorization"].should eq("Bearer #{key}")
  end

  it "takes an already-redacted secret, from the builder and from a bare value" do
    key = "synthetic-cohere-secret-key"

    client = Crig::Providers::Cohere::Client.new(Crig::Wire::Secret.from(key))
    client.api_key.should eq(key)
    client.default_headers["authorization"].should eq("Bearer #{key}")

    built = Crig::Providers::Cohere::Client.builder
      .api_key(Crig::Wire::Secret.from(key))
      .build
    built.api_key.should eq(key)
  end
end
