require "../../spec_helper"

# Ported from `rig-http/src/http_client/framing/tests.rs` (upstream #2538).
private def sse_all(body : Bytes) : Array({String, String, String})
  framer = Crig::HttpClient::SseFramer.new
  framer.push(body).map { |event| {event.event, event.data, event.id} }
end

private def sse_all(body : String) : Array({String, String, String})
  sse_all(body.to_slice)
end

describe "HttpClient::Framing (v0.43)" do
  describe "SseFramer" do
    it "terminates a line on every line ending" do
      expected = [{"message", "one", ""}]
      sse_all("data: one\n\n").should eq(expected)
      sse_all("data: one\r\n\r\n").should eq(expected)
      # A bare CR terminates a line; a trailing lone CR cannot, because the
      # `\n` of a `\r\n` pair may still arrive, so the blank line stays pending.
      sse_all("data: one\r\rdata: two\r\r").should eq(expected)
    end

    it "ignores a leading BOM" do
      sse_all("\u{feff}data: one\n\n").should eq([{"message", "one", ""}])
    end

    it "ignores a BOM split across chunks" do
      framer = Crig::HttpClient::SseFramer.new
      framer.push(Bytes[0xef]).size.should eq(0)
      framer.push(Bytes[0xbb]).size.should eq(0)
      framer.push(Bytes[0xbf]).should be_empty
      events = framer.push("data: one\n\n".to_slice)
      events.first?.try(&.data).should eq("one")
    end

    it "treats a leading colon as a comment" do
      sse_all(": keep-alive\ndata: one\n\n").should eq([{"message", "one", ""}])
    end

    it "keeps an id across events" do
      sse_all("id: 7\ndata: one\n\ndata: two\n\n").should eq([
        {"message", "one", "7"},
        {"message", "two", "7"},
      ])
    end

    it "does not carry a retry across events" do
      framer = Crig::HttpClient::SseFramer.new
      retries = framer.push("retry: 500\ndata: one\n\ndata: two\n\n".to_slice).map(&.retry)
      retries.should eq([500_i64, nil] of Int64?)
    end

    it "dispatches nothing for a blank line without data and resets the type" do
      sse_all("event: ping\n\ndata: one\n\n").should eq([{"message", "one", ""}])
    end

    it "keeps a truncated trailing event as pending bytes, never a frame" do
      framer = Crig::HttpClient::SseFramer.new
      events = framer.push("data: one\n\nevent: message_stop\ndata: {}".to_slice)
      events.size.should eq(1)
      framer.pending.should eq("event: message_stop\ndata: {}".bytesize)
    end

    it "delivers one event fewer when the last event lacks its blank line" do
      body = "event: message_start\ndata: {\"type\":\"message_start\"}\n\n" \
             "event: message_stop\ndata: {\"type\":\"message_stop\"}"
      sse_all(body).size.should eq(1)
      sse_all("#{body}\n\n").size.should eq(2)
    end

    it "yields the same events split at every offset" do
      body = "\u{feff}: hello\r\n" \
             "event: a\r\ndata: {\"n\":1}\r\n\r\n" \
             "id: x\ndata: line one\ndata: line two\n\n" \
             "\rdata: after a bare cr\r\r" \
             "retry: 12\nevent: b\ndata: last\n\n"
      bytes = body.to_slice
      whole = sse_all(bytes)
      whole.size.should eq(4)
      (0..bytes.size).each do |split|
        head = bytes[0, split]
        tail = bytes[split..]
        framer = Crig::HttpClient::SseFramer.new
        events = framer.push(head).map { |event| {event.event, event.data, event.id} }
        events += framer.push(tail).map { |event| {event.event, event.data, event.id} }
        events.should eq(whole)
      end
    end
  end

  describe "NdjsonFramer" do
    it "yields terminated lines and flushes the last one" do
      framer = Crig::HttpClient::NdjsonFramer.new
      lines = framer.push("{\"a\":1}\n\n{\"b\":2}\n{\"c\"".to_slice)
      lines.should eq([%({"a":1}).to_slice, %({"b":2}).to_slice])
      framer.pending.should eq(4)
      framer.finish.should eq("{\"c\"".to_slice)
      framer.finish.should be_nil
    end

    it "rejoins lines split across chunks" do
      framer = Crig::HttpClient::NdjsonFramer.new
      framer.push(%({"a":).to_slice).size.should eq(0)
      framer.push(%(1}\r\n).to_slice).should eq([%({"a":1}).to_slice])
    end
  end

  describe "Framing" do
    it "splits a whole body into frames" do
      frames = Crig::HttpClient::Framing::Sse.split("data: {}\n\ndata: [DONE]\n\n".to_slice)
      frames.size.should eq(2)
      frames[1].as_str.should eq("[DONE]")
    end

    it "treats a whole body as one frame and an empty body as none" do
      Crig::HttpClient::Framing::Whole.split(Bytes.empty).should be_empty
      Crig::HttpClient::Framing::Whole.split(Bytes[1, 2, 3]).size.should eq(1)
    end
  end
end
