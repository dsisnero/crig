require "../../../spec_helper"

# Anthropic's credential check (upstream `providers::anthropic::wire::Verify`
# over `client/verify.rs`, #2538, #2582): a `GET` of the Messages model list
# with the provider's own headers, whose status is the answer. A 401 or 403 is
# the credential's verdict rather than a provider failure, and the encoded
# rendering never states the key.
private record AnthropicVerifyProbe,
  method : String,
  path : String,
  api_key : String?,
  version : String?,
  beta : String?

private def anthropic_verify_server(
  status : Int32,
  body : String,
  headers : HTTP::Headers = HTTP::Headers.new,
) : {HTTP::Server, String, Channel(AnthropicVerifyProbe)}
  probes = Channel(AnthropicVerifyProbe).new(4)
  http_server = HTTP::Server.new do |context|
    request = context.request
    probes.send(
      AnthropicVerifyProbe.new(
        request.method,
        request.path,
        request.headers["x-api-key"]?,
        request.headers["anthropic-version"]?,
        request.headers["anthropic-beta"]?,
      ),
    )
    context.response.status_code = status
    headers.each { |key, value| context.response.headers[key] = value }
    context.response.content_type = "application/json"
    context.response.print(body)
  end
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }
  {http_server, "http://127.0.0.1:#{address.port}", probes}
end

private def anthropic_verify_client(base_url : String) : Crig::Providers::Anthropic::Client
  Crig::Providers::Anthropic::Client.new(
    "sk-ant-key",
    base_url,
    "2023-06-01",
    ["beta-a", "beta-b"],
  )
end

private def anthropic_verify_config(base_url : String) : Crig::Providers::Anthropic::AnthropicConfig
  Crig::Providers::Anthropic::AnthropicConfig.new(
    "sk-ant-key",
    base_url,
    "2023-06-01",
    ["beta-a", "beta-b"],
  )
end

private def anthropic_verify_wire(base_url : String) : Crig::Providers::Anthropic::Wire::Verify
  anthropic_verify_config(base_url).verify
end

describe "Anthropic's credential check (upstream #2538, #2582)" do
  it "checks the credential at the Messages model list with its own headers" do
    server, base_url, probes = anthropic_verify_server(200, %({"data":[]}))
    begin
      anthropic_verify_client(base_url).verify.should be_nil

      probe = probes.receive
      probe.method.should eq("GET")
      probe.path.should eq("/v1/models")
      probe.api_key.should eq("sk-ant-key")
      probe.version.should eq("2023-06-01")
      probe.beta.should eq("beta-a,beta-b")
    ensure
      server.close
    end
  end

  it "reads a refused credential as the credential's verdict" do
    body = %({"type":"error","error":{"type":"authentication_error"}})

    [401, 403].each do |status|
      server, base_url, _probes = anthropic_verify_server(
        status,
        body,
        HTTP::Headers{"request-id" => "req_anthropic"},
      )
      begin
        error = expect_raises(Crig::ProviderError) do
          anthropic_verify_client(base_url).verify
        end

        error.message.to_s.should start_with("invalid authentication:")
        error.kind.should eq(Crig::ErrorKind::ProviderResponse)
        error.preserved_reply?.should be_false
        error.provider_response_status.should eq(status)
        error.provider_response_body.should eq(body)
        error.retryable?.should be_false
      ensure
        server.close
      end
    end
  end

  it "keeps a server failure's reply and its retry verdict" do
    body = %({"type":"error","error":{"type":"overloaded_error"}})
    server, base_url, _probes = anthropic_verify_server(
      529,
      body,
      HTTP::Headers{"retry-after" => "20"},
    )
    begin
      error = expect_raises(Crig::ProviderError) do
        anthropic_verify_client(base_url).verify
      end

      error.message.to_s.should start_with("ProviderResponseError:")
      error.preserved_reply?.should be_true
      error.provider_response_status.should eq(529)
      error.provider_response_body.should eq(body)
      error.provider_response_headers.try(&.["retry-after"]?).should eq("20")
      error.retryable?.should be_true
    ensure
      server.close
    end
  end

  it "encodes the check without ever rendering the key" do
    wire = anthropic_verify_wire("https://api.anthropic.com")
    encoded = wire.encode(nil, Crig::Wire::Mode::Unary)

    wire.describe.name.should eq("anthropic")
    encoded.request.method.should eq("GET")
    encoded.request.resource.should eq("/v1/models")
    encoded.request.headers["x-api-key"]?.should eq("sk-ant-key")
    # Upstream's `AnthropicConfig::headers` states the credential, the version
    # and the betas, and nothing else: a `GET` carries no content negotiation.
    names = [] of String
    encoded.request.headers.each { |name, _| names << name.downcase }
    names.sort.should eq(["anthropic-beta", "anthropic-version", "x-api-key"])
    encoded.framing.should eq(Crig::HttpClient::Framing::Whole)
    encoded.body.bytes?.should be_true
    encoded.body.bytes.not_nil!.size.should eq(0)

    rendered = encoded.inspect
    rendered.should contain("GET")
    rendered.should contain("/v1/models")
    rendered.should_not contain("sk-ant-key")
  end

  it "never renders the key it was configured with" do
    client = anthropic_verify_client("https://api.anthropic.com")

    client.default_headers["x-api-key"]?.should eq("sk-ant-key")
    client.inspect.should contain("[redacted]")
    client.inspect.should_not contain("sk-ant-key")
    client.to_s.should_not contain("sk-ant-key")
  end

  it "satisfies the verify client contract" do
    anthropic_verify_client("http://127.0.0.1:1").as(Crig::Client::VerifyClient)
  end
end
