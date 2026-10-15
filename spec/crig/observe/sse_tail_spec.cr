require "../../spec_helper"

# Ported from `observe/sse_tail/tests.rs` (upstream #2502).
private def sse_tail_cases : Array({Bytes, Int32})
  [
    {"data: hi\n\n".to_slice, 0},
    {"data: hi\r\n\r\n".to_slice, 0},
    {"data: hi\r\r".to_slice, 0},
    {"data: hi\r\n\n".to_slice, 0},
    {"\u{feff}data: hi\n\n".to_slice, 0},
    {"\u{feff}".to_slice, 0},
    {Bytes[0xef, 0xbb], 2},
    {"data: hi\n\ndata: {".to_slice, 7},
    {"data: hi\r\n".to_slice, 10},
    {": heartbeat\n\ndata: hi\n\n".to_slice, 0},
    {"data: one\ndata: two\n".to_slice, 20},
  ]
end

describe "Observe::SseTail (v0.43)" do
  it "counts delimiters, BOM and partial frames independently of byte chunking" do
    sse_tail_cases.each do |bytes, expected|
      (1..bytes.size).each do |size|
        tail = Crig::Observe::SseTail.new
        (0...bytes.size).step(size) do |offset|
          tail.feed(bytes[offset, Math.min(size, bytes.size - offset)])
        end
        tail.pending.should eq(expected)
      end
    end
  end
end
