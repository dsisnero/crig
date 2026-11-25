require "../../spec_helper"

# Characterization of the `Json` whole-document decoder from `wire.rs`
# (upstream #2538, #2613): a reply that is one JSON document is the
# operation's end, and the document is kept as the reply's `raw`. Upstream has
# no direct test cells for `Json`; the contract is pinned here.
describe Crig::Wire::Json do
  it "classifies a whole-document frame as the end and the document" do
    event = WireSpecJson.new.classify(Crig::HttpClient::WireFrame.text(%({"text":"hi"})))

    event.kind.known?.should be_true
    end_value, document = event.known.not_nil!
    end_value.text.should eq("hi")
    document.as_h["text"].should eq(JSON::Any.new("hi"))
  end

  it "classifies invalid JSON as corrupt" do
    event = WireSpecJson.new.classify(Crig::HttpClient::WireFrame.text("{"))

    event.kind.corrupt?.should be_true
    event.error.should be_a(JSON::ParseException)
  end

  it "classifies a recognized document that fails typed decoding as corrupt" do
    event = WireSpecJson.new.classify(Crig::HttpClient::WireFrame.text(%({"n":1})))

    event.kind.corrupt?.should be_true
  end

  it "treats a byte frame carrying a UTF-8 document as the whole document" do
    frame = Crig::HttpClient::WireFrame.from_bytes(%({"text":"hi"}).to_slice)
    event = WireSpecJson.new.classify(frame)

    event.kind.known?.should be_true
    event.known.not_nil![0].text.should eq("hi")
  end

  it "ends the reply with the end the document states" do
    shared = wire_spec_shared
    writer = WireSpecOut.new(shared)

    flow = WireSpecJson.new.decode({WireSpecEnd.new("hi"), JSON.parse(%({"text":"hi"}))}, writer)

    flow.ended?.should be_true
    shared.end_value.not_nil!.text.should eq("hi")
    # The reply's `raw` is the driver's to record, never the decoder's.
    shared.document.should be_nil
  end

  it "reports a truncated reply when the frames ran out without an end" do
    shared = wire_spec_shared
    writer = WireSpecOut.new(shared)

    expect_raises(Crig::ProviderError) do
      WireSpecJson.new.eof(writer)
    end
  end
end
