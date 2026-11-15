require "../../../spec_helper"

# Gemini's credential check (upstream `providers::gemini::model_listing.rs`'s
# `VerifyKey` over `client/verify.rs`, #2538, #2582): a `GET` of the model list
# whose credential travels as a `?key=` query, so the check is the status and a
# 401 or 403 is the credential's verdict. The encoded rendering keeps the
# authentication and never states it (#2546).
private record GeminiVerifyProbe, method : String, path : String, key : String?

private def gemini_verify_server(
  status : Int32,
  body : String,
  headers : HTTP::Headers = HTTP::Headers.new,
) : {HTTP::Server, String, Channel(GeminiVerifyProbe)}
  probes = Channel(GeminiVerifyProbe).new(4)
  http_server = HTTP::Server.new do |context|
    request = context.request
    probes.send(GeminiVerifyProbe.new(request.method, request.path, request.query_params["key"]?))
    context.response.status_code = status
    headers.each { |key, value| context.response.headers[key] = value }
    context.response.content_type = "application/json"
    context.response.print(body)
  end
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }
  {http_server, "http://127.0.0.1:#{address.port}", probes}
end

private def gemini_verify_client(base_url : String) : Crig::Providers::Gemini::Client
  Crig::Providers::Gemini::Client.new("synthetic-gemini-key", base_url)
end

describe "Gemini's credential check (upstream #2538, #2582)" do
  it "checks the key at the model list with the query credential" do
    server, base_url, probes = gemini_verify_server(
      200,
      %({"models":[{"name":"models/gemini-2.5-flash"}]}),
    )
    begin
      gemini_verify_client(base_url).verify.should be_nil

      probe = probes.receive
      probe.method.should eq("GET")
      probe.path.should eq("/v1beta/models")
      probe.key.should eq("synthetic-gemini-key")
    ensure
      server.close
    end
  end

  it "honours the page's optional cursor when the reply carries one" do
    # The check does not page: a reply naming a cursor still verifies.
    server, base_url, _probes = gemini_verify_server(
      200,
      %({"models":[],"nextPageToken":"next-page"}),
    )
    begin
      gemini_verify_client(base_url).verify.should be_nil
    ensure
      server.close
    end
  end

  it "reads a refused key as the credential's verdict" do
    body = %({"error":{"code":400,"message":"API key not valid","status":"INVALID_ARGUMENT"}})

    [401, 403].each do |status|
      server, base_url, _probes = gemini_verify_server(status, body)
      begin
        error = expect_raises(Crig::ProviderError) do
          gemini_verify_client(base_url).verify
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
    body = %({"error":{"code":503,"message":"overloaded","status":"UNAVAILABLE"}})
    server, base_url, _probes = gemini_verify_server(
      503,
      body,
      HTTP::Headers{"retry-after" => "20"},
    )
    begin
      error = expect_raises(Crig::ProviderError) do
        gemini_verify_client(base_url).verify
      end

      error.message.to_s.should start_with("ProviderResponseError:")
      error.preserved_reply?.should be_true
      error.provider_response_status.should eq(503)
      error.provider_response_body.should eq(body)
      error.provider_response_headers.try(&.["retry-after"]?).should eq("20")
      error.retryable?.should be_true
    ensure
      server.close
    end
  end

  # Upstream's `VerifyKeyDecoder`: a page the wire recognizes must decode, a
  # body it does not recognize is skipped, and a success status verifies even
  # with no body at all.
  it "fails a recognized page that does not decode" do
    server, base_url, _probes = gemini_verify_server(200, %({"models":42}))
    begin
      error = expect_raises(Crig::ProviderError) do
        gemini_verify_client(base_url).verify
      end

      [Crig::ErrorKind::Json, Crig::ErrorKind::Response].should contain(error.kind)
    ensure
      server.close
    end
  end

  it "verifies a success status that carries no body at all" do
    server, base_url, _probes = gemini_verify_server(204, "")
    begin
      gemini_verify_client(base_url).verify.should be_nil
    ensure
      server.close
    end
  end

  it "renders the check without removing or stating its authentication" do
    wire = Crig::Providers::Gemini::Wire::VerifyKey.for_client(
      gemini_verify_client("https://generativelanguage.googleapis.com"),
    )
    encoded = wire.encode(nil, Crig::Wire::Mode::Unary)

    # Authentication is intact on the request itself.
    encoded.request.method.should eq("GET")
    encoded.request.resource.should eq("/v1beta/models?key=synthetic-gemini-key")
    encoded.framing.should eq(Crig::HttpClient::Framing::Whole)
    wire.describe.name.should eq(Crig::Providers::Gemini::PROVIDER_NAME)
    wire.decoder.should be_a(Crig::Providers::Gemini::VerifyKeyDecoder)

    # The rendering keeps what identifies the request and states no key.
    rendered = encoded.inspect
    rendered.should contain("GET")
    rendered.should contain("/v1beta/models")
    rendered.should_not contain("synthetic-gemini-key")
    rendered.should_not contain("redacted")
  end

  it "satisfies the verify client contract" do
    gemini_verify_client("http://127.0.0.1:1").as(Crig::Client::VerifyClient)
  end
end
