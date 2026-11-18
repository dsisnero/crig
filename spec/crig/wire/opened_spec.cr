require "../../spec_helper"

# The reply a transport opened (upstream `driver::Opened`): its frames, in order,
# and the facts the transport owns — the request id, the status and headers that
# enrich a unary failure, the concrete route a listing names, and the whole body
# a decoder may leave unrecorded.
#
# `with_frames` is what a transport that wraps another uses to watch or rewrite a
# reply in flight: it replaces the frames and keeps **every** fact. That is what
# makes a wrapping transport safe — a site that rebuilds the reply by hand has to
# remember all six, and a fact added later is silently dropped there.
private alias WireFrame = Crig::HttpClient::WireFrame

private def opened_reply : Crig::Wire::Opened(WireFrame)
  Crig::Wire::Opened(WireFrame).new([WireFrame.text("first")])
    .with_request_id("req_1")
    .with_http(200, HTTP::Headers{"x-test" => "1"})
    .with_route("/v1/chat/completions")
    .with_document(JSON.parse(%({"ok":true})))
end

describe Crig::Wire::Opened do
  it "reports the facts a transport stated about its reply" do
    opened = opened_reply

    opened.request_id.should eq("req_1")
    opened.status.should eq(200)
    opened.headers.try(&.["x-test"]?).should eq("1")
    opened.route.should eq("/v1/chat/completions")
    opened.document.should eq(JSON.parse(%({"ok":true})))
  end

  it "treats an empty request id as no id" do
    Crig::Wire::Opened(WireFrame).new([] of WireFrame).with_request_id("").request_id.should be_nil
    Crig::Wire::Opened(WireFrame).new([] of WireFrame).with_request_id(nil).request_id.should be_nil
  end

  it "replaces a reply's frames and keeps every fact the transport owns" do
    mapped = opened_reply.with_frames([WireFrame.text("mapped")])

    mapped.frames.size.should eq(1)
    mapped.request_id.should eq("req_1")
    mapped.status.should eq(200)
    mapped.headers.try(&.["x-test"]?).should eq("1")
    mapped.route.should eq("/v1/chat/completions")
    mapped.document.should eq(JSON.parse(%({"ok":true})))
  end
end
