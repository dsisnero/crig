require "../../spec_helper"

# Ported from `streaming/unknown_payload_tests.rs` (upstream #2419).
describe "Streaming::UnknownPayload (v0.43)" do
  it "never exposes payload content in its rendering" do
    payload = Crig::Streaming::UnknownPayload.new(JSON.parse(%({"secret_field":"SENSITIVE-CONTENT"})))
    rendered = payload.inspect
    rendered.should_not contain("SENSITIVE-CONTENT")
    rendered.should_not contain("secret_field")
    rendered.should contain("redacted")
  end

  it "round-trips transparently through JSON" do
    value = JSON.parse(%({"type":"future_event","n":1}))
    payload = Crig::Streaming::UnknownPayload.new(value)
    payload.to_json.should eq(value.to_json)

    decoded = Crig::Streaming::UnknownPayload.from_json(payload.to_json)
    decoded.should eq(payload)
  end
end
