require "./support/anthropic_native"

describe "native Messages content deltas" do
  it "appends text and preserves unknown delta fields in the native item" do
    deltas = JSON.parse(%([{"type":"text_delta","text":"hello"},{"type":"future_delta_kind","value":"test"}])).as_a
    reply = MessagesNativeHistory.decode(MessagesNativeHistory.reply([MessagesNativeHistory.block(0, JSON.parse(%({"type":"text","text":""})), deltas)]))
    reply.choice.first.text.not_nil!.text.should eq("hello")
    reply.choice.first.native_item.not_nil!["value"].as_s.should eq("test")
  end
end
