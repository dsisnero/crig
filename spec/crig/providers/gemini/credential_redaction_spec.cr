require "../../../spec_helper"

# The credential sweep, Gemini's family (upstream #2546): nothing that holds the
# key renders it. `AnthropicKey` is the pattern — the value is a `Wire::Secret`,
# so `inspect`/`to_s` on the credential, the client, its ext, its builder and
# the interactions client are all the sentinel, while the accessors the request
# reads (`api_key` for the `?key=` query and `x-goog-api-key`) still hand the
# token over.
#
# Gemini's own upstream cells cover the encoded request's rendering
# (`spec/crig/providers/gemini/verify_spec.cr`); these are the legacy client's.
describe "Gemini's credential never renders (upstream #2546)" do
  it "keeps a credential out of every rendering, and still exposes it" do
    key = "synthetic-gemini-api-key"
    api_key = Crig::Providers::Gemini::GeminiApiKey.new(key)

    api_key.value.should eq(key)
    api_key.secret.expose.should eq(key)
    api_key.inspect.should contain("[redacted]")
    api_key.inspect.should_not contain(key)
    api_key.to_s.should_not contain(key)
  end

  it "keeps a client's key out of every rendering, and still sends it" do
    key = "synthetic-gemini-client-key"
    client = Crig::Providers::Gemini::Client.new(key)

    client.ext.api_key.should eq(key)
    client.build_uri("/v1beta/models").should contain("key=#{key}")
    client.inspect.should contain("[redacted]")
    client.inspect.should_not contain(key)
    client.to_s.should_not contain(key)
    client.ext.inspect.should_not contain(key)
  end

  it "keeps a builder's key out of every rendering, and builds a client with it" do
    key = "synthetic-gemini-builder-key"
    builder = Crig::Providers::Gemini::Client.builder.api_key(key)

    builder.inspect.should_not contain(key)
    builder.to_s.should_not contain(key)

    client = builder.build
    client.ext.api_key.should eq(key)
    client.build_uri("/v1beta/models").should contain("key=#{key}")
  end

  it "keeps the interactions wire's key out of every rendering, and still sends it" do
    key = "synthetic-gemini-interactions-key"
    config = Crig::Providers::Gemini::GeminiConfig.new(key)
    wire = config.interactions("gemini-2.5-flash")

    wire.inspect.should_not contain(key)
    wire.to_s.should_not contain(key)
    wire.provider.inspect.should_not contain(key)
    # It is sent in the header, and only there.
    encoded = wire.encode(
      Crig::Completion::Request::CompletionRequest.new(
        chat_history: [Crig::Completion::Message.user("probe")],
      ),
      Crig::Wire::Mode::Unary,
    )
    encoded.request.headers["x-goog-api-key"].should eq(key)
    encoded.request.query.should be_nil
    encoded.inspect.should_not contain(key)
  end

  it "takes an already-redacted secret everywhere" do
    key = "synthetic-gemini-secret-key"
    secret = Crig::Wire::Secret.from(key)

    Crig::Providers::Gemini::Client.new(secret).ext.api_key.should eq(key)
    Crig::Providers::Gemini::GeminiConfig.new(secret).interactions("gemini-2.5-flash").provider.api_key.expose.should eq(key)
    Crig::Providers::Gemini::Client.builder
      .api_key(Crig::Providers::Gemini::GeminiApiKey.new(secret))
      .build.ext.api_key.should eq(key)
  end
end
