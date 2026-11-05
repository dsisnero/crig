require "../../spec_helper"

# Characterization of the frame-fed driver core from `driver.rs` (upstream
# #2538, #2613): triage a classified frame, feed frames already in hand
# through a wire's decoder, and settle the reply into its response. Upstream
# exercises these through the async `Model`/`Streamed`; those layers are not
# ported yet, so the contracts are pinned here.
describe Crig::Driver do
  describe ".decode_body" do
    it "decodes a whole-document reply into the operation's response" do
      response = Crig::Driver.decode_body(
        WireSpecEchoWire.new,
        WireSpecFold.new,
        %({"text":"hi"}),
        Crig::Wire::Reply.new(provider: "echo"),
      )

      response.text.should eq("hi")
    end

    it "raises the unified decode failure on a corrupt frame" do
      error = expect_raises(Crig::ProviderError) do
        Crig::Driver.decode_body(
          WireSpecEchoWire.new,
          WireSpecFold.new,
          "{",
          Crig::Wire::Reply.new(provider: "echo"),
        )
      end
      error.kind.should eq(Crig::ErrorKind::Json)
      # The parser's own words survive the classification.
      error.message.to_s.should start_with("JsonError:")
    end
  end

  describe ".feed" do
    it "raises the truncated failure when the frames run out without an end" do
      error = expect_raises(Crig::ProviderError) do
        Crig::Driver.feed(WireSpecJson.new, wire_spec_shared, [] of Crig::HttpClient::WireFrame)
      end
    end

    it "stops at the provider's end without a trailing EOF decision" do
      shared = wire_spec_shared

      Crig::Driver.feed(
        WireSpecJson.new,
        shared,
        [Crig::HttpClient::WireFrame.text(%({"text":"hi"}))],
      )

      shared.end_value.not_nil!.text.should eq("hi")
    end
  end

  describe ".triage" do
    it "turns a known event into an event item" do
      known = Crig::Wire::WireEvent(Tuple(WireSpecEnd, JSON::Any)).known(
        {WireSpecEnd.new("hi"), JSON.parse(%({"text":"hi"}))}
      )

      item = Crig::Driver.triage(known)
      item.kind.event?.should be_true
      item.event.not_nil![0].text.should eq("hi")
    end

    it "keeps an unmodeled payload as an unknown item, never dropping it" do
      unknown = Crig::Wire::WireEvent(Tuple(WireSpecEnd, JSON::Any)).unrecognized("future", "detail")

      item = Crig::Driver.triage(unknown)
      item.kind.unknown?.should be_true
    end

    it "turns a corrupt frame into the unified failure that ends the reply" do
      corrupt = Crig::Wire::WireEvent(Tuple(WireSpecEnd, JSON::Any)).corrupt(
        JSON::ParseException.new("bad", 0, 0)
      )

      error = expect_raises(Crig::ProviderError) do
        Crig::Driver.triage(corrupt)
      end
      error.kind.should eq(Crig::ErrorKind::Json)
      error.message.to_s.should contain("bad")
    end
  end

  describe ".settle" do
    it "finishes the reply with the driver's facts when it reported a raw body" do
      fold = WireSpecRecordingFold(WireSpecEcho).new
      shared = wire_spec_recording_shared(fold)
      shared.end_value = WireSpecEnd.new("hi")
      shared.raw = JSON.parse(%({"decoder":true}))

      response = Crig::Driver.settle(
        shared,
        Crig::Wire::Reply.new(
          provider: "echo",
          raw: JSON.parse(%({"driver":true})),
          provider_request_id: "req_1",
        ),
      )

      response.text.should eq("hi")
      last = fold.last_reply.not_nil!
      last.provider.should eq("echo")
      last.provider_request_id.should eq("req_1")
      last.raw.should eq(JSON.parse(%({"driver":true})))
    end

    it "falls back to the decoder's recorded raw when the reply's raw is null" do
      fold = WireSpecRecordingFold(WireSpecEcho).new
      shared = wire_spec_recording_shared(fold)
      shared.end_value = WireSpecEnd.new("hi")
      shared.raw = JSON.parse(%({"decoder":true}))

      Crig::Driver.settle(shared, Crig::Wire::Reply.new(provider: "echo"))

      fold.last_reply.not_nil!.raw.should eq(JSON.parse(%({"decoder":true})))
    end
  end
end
