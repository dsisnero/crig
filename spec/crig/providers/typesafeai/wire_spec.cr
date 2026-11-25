require "../../../spec_helper"

# Typesafe's Jev evaluation wire (upstream `rig-typesafeai/src/wire.rs`, #2550):
# one unary `POST {endpoint}` — `https://api.typesafe.ai/v1/systemone` by
# default — carrying the model, the shared state and the questions, whose reply
# is one JSON document. The credential is a `Wire::Secret`, so a stored or
# rendered configuration never states it.
private alias JevConfig = Crig::Providers::Typesafeai::JevConfig
private alias JevRequest = Crig::Providers::Typesafeai::Request

# `fixtures/triage.json`'s reply, verbatim: a mixed batch of one choice, one
# score and one noul question.
JEV_TRIAGE_REPLY = %({"model":"jev-1.13.0","answers":{"route":{"type":"choice","choice":"billing","confidence":1.0,"probabilities":{"billing":1.0,"technical":0.0,"other":0.0}},"urgency":{"type":"score","score":2.0,"confidence":1.0,"legend":{"0":"No deadline","1":"Within a week","2":"Today"},"probabilities":{"0":0.0,"1":0.0,"2":1.0}},"refund_requested":{"type":"noul","noul":0.99}},"usage":{"input_tokens":403,"output_tokens":70}})

# That fixture's request, as its own JSON.
JEV_TRIAGE_REQUEST = %({"state":{"message":"I was charged twice. Please refund the duplicate today."},"questions":{"route":{"type":"choice","instructions":"Which team should handle the customer message?","criteria":{"billing":"Charges, payments, and refunds","technical":"Software faults","other":"Anything else"}},"urgency":{"type":"score","instructions":"How soon does the customer ask for action?","criteria":["No deadline","Within a week","Today"]},"refund_requested":{"type":"noul","instructions":"Does the customer explicitly request a refund?"}}})

private def jev_request : JevRequest
  parsed = JSON.parse(JEV_TRIAGE_REQUEST)
  JevRequest.new(parsed["state"], parsed["questions"])
end

private def jev_config(token : String = "jev-test-token") : JevConfig
  JevConfig.new(token)
end

private def jev_with_env(vars : Hash(String, String?), &) : Nil
  previous = {} of String => String?
  vars.each_key { |name| previous[name] = ENV[name]? }
  vars.each do |name, value|
    if value
      ENV[name] = value
    else
      ENV.delete(name)
    end
  end
  begin
    yield
  ensure
    previous.each do |name, value|
      if value
        ENV[name] = value
      else
        ENV.delete(name)
      end
    end
  end
end

describe Crig::Providers::Typesafeai::JevConfig do
  it "addresses the systemone endpoint with its credential" do
    encoded = jev_config.encode(jev_request, Crig::Wire::Mode::Unary)

    encoded.request.method.should eq("POST")
    encoded.request.headers["Authorization"].should eq("Bearer jev-test-token")
    encoded.request.headers["Content-Type"].should eq("application/json")
    encoded.framing.should eq(Crig::HttpClient::Framing::Whole)
    encoded.request_id_header.should eq("x-typesafe-request-id")
    encoded.route.should eq("/v1/systemone")

    body = JSON.parse(String.new(encoded.body.bytes.not_nil!))
    # The model the configuration carries is flattened beside the request.
    body["model"].as_s.should eq("jev-latest")
    body["state"].should eq(JSON.parse(JEV_TRIAGE_REQUEST)["state"])
    body["questions"].should eq(JSON.parse(JEV_TRIAGE_REQUEST)["questions"])

    descriptor = jev_config.describe
    descriptor.name.should eq("typesafeai")
    descriptor.model.should eq("jev-latest")
  end

  it "takes another model and endpoint" do
    encoded = jev_config
      .model("jev-2")
      .with_endpoint("https://proxy.example.com/v1/systemone")
      .encode(jev_request, Crig::Wire::Mode::Unary)

    encoded.request.headers["Authorization"].should eq("Bearer jev-test-token")
    JSON.parse(String.new(encoded.body.bytes.not_nil!))["model"].as_s.should eq("jev-2")
    jev_config.describe.model.should eq("jev-latest")
  end

  it "refuses an empty credential or model before sending" do
    expect_raises(Crig::EncodeError) do
      jev_config(token: "").encode(jev_request, Crig::Wire::Mode::Unary)
    end

    error = expect_raises(Crig::EncodeError) do
      jev_config.model("").encode(jev_request, Crig::Wire::Mode::Unary)
    end
    error.provider_error.kind.request?.should be_true
    expect_raises(Crig::EncodeError) do
      jev_config.model("  ").encode(jev_request, Crig::Wire::Mode::Unary)
    end
  end

  # upstream `redacts_configuration`
  it "never renders or serializes its credential" do
    token = "jev-live-do-not-print"
    config = jev_config(token)

    config.token.expose.should eq(token)
    config.inspect.should contain("[redacted]")
    config.inspect.should_not contain(token)
    config.to_s.should_not contain(token)

    json = config.to_json
    json.should contain("[redacted]")
    json.should_not contain(token)

    reloaded = JevConfig.from_json(json)
    reloaded.token.empty?.should be_true
    reloaded.model.should eq("jev-latest")
    reloaded.endpoint.should eq(Crig::Providers::Typesafeai::JEV_ENDPOINT)
  end

  it "reads JEV_TOKEN and refuses a blank one" do
    jev_with_env({"JEV_TOKEN" => "jev-env-token"}) do
      JevConfig.from_env.token.expose.should eq("jev-env-token")
    end

    jev_with_env({"JEV_TOKEN" => nil}) do
      error = expect_raises(Crig::Client::ProviderClientError) do
        JevConfig.from_env
      end
      error.kind.environment_variable?.should be_true
      error.var_name.should eq("JEV_TOKEN")
    end

    jev_with_env({"JEV_TOKEN" => "  "}) do
      expect_raises(Exception, "credential is empty") do
        JevConfig.from_env
      end
    end
  end

  # upstream `recorded_mixed_batch`
  it "folds the recorded mixed batch" do
    # A unary reply's document is the body the transport states, as a real HTTP
    # reply does (a JSON wire names no reassembler).
    transport = WireSpecLocalTransport.new(
      [Crig::HttpClient::WireFrame.text(JEV_TRIAGE_REPLY)],
      request_id: "typesafe-request-1",
      document: JSON.parse(JEV_TRIAGE_REPLY),
    )
    response = Crig::Driver::Model.new(jev_config, transport).call(jev_request)

    response.model.should eq("jev-1.13.0")
    response.answers["route"]["choice"].as_s.should eq("billing")
    response.answers["route"]["probabilities"]["billing"].as_f.should eq(1.0)
    response.answers["urgency"]["score"].as_f.should eq(2.0)
    response.answers["urgency"]["legend"]["2"].as_s.should eq("Today")
    response.answers["refund_requested"]["noul"].as_f.should eq(0.99)
    response.usage.try(&.input_tokens).should eq(403)
    response.usage.try(&.output_tokens).should eq(70)
    # The driver's facts reach the response, and the whole document is kept.
    response.provider_request_id.should eq("typesafe-request-1")
    response.raw.should eq(JSON.parse(JEV_TRIAGE_REPLY))
  end
end
