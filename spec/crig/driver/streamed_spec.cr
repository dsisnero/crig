require "../../spec_helper"

# Characterization of the streaming driver from `driver.rs`/`streaming/mod.rs`
# (upstream #2538, #2613): `Model#stream` opens the reply lazily, `Streamed`
# yields the reply's items with the fold absorbing each event, and `finish`
# folds them with the provider's end into the response.
describe Crig::Streaming::Streamed do
  it "yields events, then folds them with the end into the response" do
    transport = WireSpecStreamTransport.new(stream_frames("a", "b", "stop"), request_id: "req_1")
    stream = Crig::Driver::Model.new(WireSpecStreamWire.new, transport).stream("hi")

    stream.next_item.not_nil!.event.should eq("a")
    stream.next_item.not_nil!.event.should eq("b")
    stream.next_item.should be_nil

    response = stream.finish
    response.text.should eq("ab!")
    response.provider.should eq("stream")
    response.provider_request_id.should eq("req_1")
  end

  it "opens the reply lazily, on the first read" do
    transport = WireSpecStreamTransport.new(stream_frames("stop"))
    stream = Crig::Driver::Model.new(WireSpecStreamWire.new, transport).stream("hi")

    transport.opened_count.should eq(0)
    stream.next_item.should be_nil
    transport.opened_count.should eq(1)
  end

  it "raises the truncated failure when the provider never ended" do
    transport = WireSpecStreamTransport.new(stream_frames("a", "b"))
    stream = Crig::Driver::Model.new(WireSpecStreamWire.new, transport).stream("hi")

    stream.next_item.not_nil!.event.should eq("a")

    error = expect_raises(Crig::ProviderError) do
      stream.finish
    end
  end

  it "finishes a reply the decoder ended at EOF" do
    transport = WireSpecStreamTransport.new(stream_frames("a", "b", "stop"))
    stream = Crig::Driver::Model.new(WireSpecStreamWire.new, transport).stream("hi")

    response = stream.finish
    response.text.should eq("ab!")
  end
end
