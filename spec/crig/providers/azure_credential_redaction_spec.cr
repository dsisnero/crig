require "../../spec_helper"

# The credential sweep's shared policy (upstream #2546): a client never renders
# the credential it holds. `AnthropicKey` is the pattern — the value is a
# `Wire::Secret`, so every rendering of the credential, of the parameter struct
# that carries it, and of the client is the sentinel, while the one accessor the
# request needs still hands the token over.
#
# Azure has no upstream wire of its own (upstream retired this client with the
# client collapse), so these are the port's rendering cells: the `api-key`
# header and the Entra bearer still reach the request.
describe "Azure's credential never renders (upstream #2546)" do
  it "keeps an api-key out of every rendering, and still sends it" do
    key = "synthetic-azure-api-key"
    auth = Crig::Providers::Azure::AzureOpenAIAuth.api_key(key)

    auth.value.should eq(key)
    auth.secret.expose.should eq(key)
    auth.headers["api-key"].should eq(key)
    auth.inspect.should contain("[redacted]")
    auth.inspect.should_not contain(key)
    auth.to_s.should_not contain(key)
  end

  it "keeps an Entra token out of every rendering, and still sends it" do
    token = "synthetic-azure-entra-token"
    auth = Crig::Providers::Azure::AzureOpenAIAuth.token(token)

    auth.value.should eq(token)
    auth.headers["Authorization"].should eq("Bearer #{token}")
    auth.inspect.should contain("[redacted]")
    auth.inspect.should_not contain(token)
    auth.to_s.should_not contain(token)
  end

  it "takes an already-redacted secret" do
    auth = Crig::Providers::Azure::AzureOpenAIAuth.api_key(Crig::Wire::Secret.from("synthetic-azure-key"))

    auth.value.should eq("synthetic-azure-key")
    auth.headers["api-key"].should eq("synthetic-azure-key")
  end

  it "keeps a client's credential out of every rendering" do
    key = "synthetic-azure-client-key"
    client = Crig::Providers::Azure::Client.builder
      .api_key(key)
      .azure_endpoint("https://synthetic.openai.azure.com")
      .build

    client.auth.headers["Authorization"].should eq("Bearer #{key}")
    client.inspect.should_not contain(key)
    client.to_s.should_not contain(key)

    builder = Crig::Providers::Azure::Client.builder.api_key(key)
    builder.inspect.should_not contain(key)
    builder.to_s.should_not contain(key)
  end

  it "keeps the parameter struct's credential out of every rendering" do
    key = "synthetic-azure-params-key"
    params = Crig::Providers::Azure::AzureOpenAIClientParams.new(key, "2024-10-21", "https://synthetic.openai.azure.com")

    params.api_key.expose.should eq(key)
    params.inspect.should_not contain(key)
    params.to_s.should_not contain(key)

    client = Crig::Providers::Azure::Client.from_val(params)
    client.auth.value.should eq(key)
  end
end
