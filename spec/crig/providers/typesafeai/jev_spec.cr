require "../../../spec_helper"

# The Jev client (upstream `rig-typesafeai/src/wire.rs`'s `Jev`, #2550): its
# configuration on a transport, the evaluation model it builds, and the
# `Crig::Decision::Source` it answers on. Upstream writes these cells against
# an httpmock server; the port uses the recorded reply on a scripted transport
# and a local server for the rejected one.
private alias JevConfig = Crig::Providers::Typesafeai::JevConfig
private alias JevJev = Crig::Providers::Typesafeai::Jev
private alias JevNoul = Crig::Decision::Noul
private alias JevSource = Crig::Decision::Source

# `fixtures/triage.json`'s reply, narrowed to the one question these cells ask
# (a reply keyed by other ids is a refusal, so a batch must match its query).
JEV_CLIENT_REPLY = %({"model":"jev-1.13.0","answers":{"ready":{"type":"noul","noul":0.8}},"usage":{"input_tokens":12,"output_tokens":3}})

# A reply is one document, so the transport states it as the unary body too.
private def jev_client_transport(reply : String = JEV_CLIENT_REPLY) : WireSpecLocalTransport
  WireSpecLocalTransport.new(
    [Crig::HttpClient::WireFrame.text(reply)],
    request_id: "typesafe-client-1",
    document: JSON.parse(reply),
  )
end

private def jev_client(reply : String = JEV_CLIENT_REPLY) : JevJev(WireSpecLocalTransport)
  JevConfig.new("jev-client-token").connect(jev_client_transport(reply))
end

# A helper whose parameter is the contract itself: every decision source is
# usable here, whatever mechanism answers.
private def jev_decide(source : JevSource, state, query) : Float64
  source.evaluate(state, query).answers.as(JevNoulAnswer).noul
end

private alias JevNoulAnswer = Crig::Decision::NoulAnswer

describe Crig::Providers::Typesafeai::Jev do
  it "builds the evaluation model from its configuration" do
    client = JevConfig.new("jev-token").model("jev-test").connect(jev_client_transport)

    client.config.model.should eq("jev-test")
    client.transport.should be_a(WireSpecLocalTransport)
    client.evaluation.wire.should eq(client.config)
  end

  it "reads the credential from JEV_TOKEN" do
    previous = ENV["JEV_TOKEN"]?
    ENV["JEV_TOKEN"] = "jev-env-token"
    begin
      client = JevJev.from_env
      client.config.token.expose.should eq("jev-env-token")
      client.config.model.should eq("jev-latest")
      client.config.endpoint.should eq(Crig::Providers::Typesafeai::JEV_ENDPOINT)
    ensure
      if previous
        ENV["JEV_TOKEN"] = previous
      else
        ENV.delete("JEV_TOKEN")
      end
    end
  end

  it "answers a typed query through its own evaluate" do
    result = jev_client.evaluate({"message" => "ready"}, JevNoul.new("Is the customer ready?").named("ready"))

    result.answers.noul.should eq(0.8)
    result.model.should eq("jev-1.13.0")
    result.usage.try(&.input_tokens).should eq(12)
    result.provider_request_id.should eq("typesafe-client-1")
  end

  it "is one decision source among others" do
    jev_decide(
      jev_client,
      "state",
      JevNoul.new("Does the customer want a refund?").named("ready"),
    ).should eq(0.8)
  end

  it "sends through a transport the caller supplies" do
    replacement = WireSpecLocalTransport.new([] of Crig::HttpClient::WireFrame)
    client = JevConfig.new("jev-token").connect(jev_client_transport)

    client.with_http(replacement).transport.should be(replacement)
    client.with_http(replacement).config.should eq(client.config)
  end

  # upstream `preserves_http_error_metadata`
  it "keeps a refused reply's status, body and request id" do
    {429, 529}.each do |code|
      server = LocalSpecServer.start do |context|
        context.response.status_code = code
        context.response.headers["content-type"] = "application/json"
        context.response.headers["x-typesafe-request-id"] = "error-request"
        context.response.print(%({"error":"overloaded"}))
      end
      next unless server

      begin
        client = JevConfig.new("jev-token")
          .with_endpoint("#{server.base_url}/v1/systemone")
          .connect(Crig::Driver::HttpTransport.new(Crig::HttpClient::Native.new(server.base_url)))

        error = expect_raises(Crig::ProviderError) do
          client.evaluate("state", JevNoul.new("Ready?").named("ready"))
        end

        error.kind.provider_response?.should be_true
        error.provider_response_status.should eq(code)
        error.provider_response_body.should eq(%({"error":"overloaded"}))
        error.provider_request_id.should eq("error-request")
        error.retryable?.should be_true
      ensure
        server.close
      end
    end
  end

  # upstream `an_unbuildable_request_is_a_request_failure`. Rust's `http`
  # rejects the spelling it used (`http://bad host`) while Crystal's `URI` and
  # `HTTP::Request` accept it, so the port asserts the invariant with a target
  # Crystal refuses: a request that cannot be built is a request failure, not a
  # transport fault.
  it "refuses a request the endpoint cannot address" do
    config = JevConfig.new("jev-token").with_endpoint("not a url")

    error = expect_raises(Crig::EncodeError) do
      config.encode(
        Crig::Providers::Typesafeai::Request.new(JSON.parse(%({"a":1})), JSON.parse(%({}))),
        Crig::Wire::Mode::Unary,
      )
    end

    report = error.provider_error.report
    report.kind.should eq(Crig::ErrorKind::Request)
    report.retryable.should be_false
  end
end
