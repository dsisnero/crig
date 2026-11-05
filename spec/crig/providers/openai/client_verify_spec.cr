require "../../../spec_helper"

# The client's credential check (ported from `client/verify.rs` and
# `client/openai.rs::verify`, upstream #2582): the verify wire's empty request
# is answered by the reply's status, and a 401 or 403 is a verdict on the
# credential rather than a provider failure. Only a refused credential
# reclassifies; every other failure keeps the reply and its retry verdict.
private record VerifyProbe, method : String, path : String, authorization : String?

private def verify_request_server(
  status : Int32,
  body : String,
  headers : HTTP::Headers = HTTP::Headers.new,
) : {HTTP::Server, String, Channel(VerifyProbe)}
  probes = Channel(VerifyProbe).new(4)
  http_server = HTTP::Server.new do |context|
    request = context.request
    probes.send(VerifyProbe.new(request.method, request.path, request.headers["Authorization"]?))
    context.response.status_code = status
    headers.each { |key, value| context.response.headers[key] = value }
    context.response.content_type = "application/json"
    context.response.print(body)
  end
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }
  {http_server, "http://127.0.0.1:#{address.port}", probes}
end

private def verify_client(base_url : String) : Crig::Providers::OpenAI::Client
  Crig::Providers::OpenAI::Client.new("sk-test", base_url)
end

describe "the OpenAI client's credential check (upstream #2582)" do
  it "checks the configured credential at the dialect's verification path" do
    server, base_url, probes = verify_request_server(200, %({"object":"list","data":[]}))
    begin
      verify_client(base_url).verify.should be_nil

      probe = probes.receive
      probe.method.should eq("GET")
      probe.path.should eq("/models")
      probe.authorization.should eq("Bearer sk-test")
    ensure
      server.close
    end
  end

  it "reads a 401 or 403 as a verdict on the credential, keeping its reply" do
    body = %({"error":{"message":"bad key"}})

    [401, 403].each do |status|
      server, base_url, _probes = verify_request_server(
        status,
        body,
        HTTP::Headers{"x-request-id" => "req_verify"},
      )
      begin
        error = expect_raises(Crig::ProviderError) { verify_client(base_url).verify }

        error.message.to_s.should start_with("invalid authentication:")
        error.kind.should eq(Crig::ErrorKind::ProviderResponse)
        error.preserved_reply?.should be_false
        error.provider_response_status.should eq(status)
        error.provider_response_body.should eq(body)
        error.provider_request_id.should eq("req_verify")
        error.retryable?.should be_false
      ensure
        server.close
      end
    end
  end

  it "keeps a server failure's reply and its retry verdict" do
    body = %({"error":{"message":"overloaded"}})
    server, base_url, _probes = verify_request_server(
      503,
      body,
      HTTP::Headers{"Retry-After" => "20", "x-request-id" => "req_503"},
    )
    begin
      error = expect_raises(Crig::ProviderError) { verify_client(base_url).verify }

      error.message.to_s.should start_with("ProviderResponseError:")
      error.preserved_reply?.should be_true
      error.provider_response_status.should eq(503)
      error.provider_response_body.should eq(body)
      error.provider_response_headers.try(&.["Retry-After"]?).should eq("20")
      error.provider_request_id.should eq("req_503")
      error.retryable?.should be_true
    ensure
      server.close
    end
  end

  it "states the configuration its verification wire is built from" do
    client = Crig::Providers::OpenAI::Client.new("sk-config", "https://example.test/v1")

    config = client.config
    config.dialect.name.should eq("openai")
    config.base_url.should eq("https://example.test/v1")
    config.api_key.expose.should eq("sk-config")
    config.verify?.should be_true
  end

  # Upstream's `Verify` capability: a client answers whether the configured
  # credential is accepted, so the contract has a production implementor.
  it "satisfies the verify client contract" do
    verify_client("http://127.0.0.1:1").as(Crig::Client::VerifyClient)
  end
end
