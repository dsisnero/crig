require "../../../../spec_helper"
require "../../../../support/messages_native_history"
private alias MND = MessagesNativeHistory

describe "Messages indexed native decoder" do
  it "assembles thinking and every signature fragment into the native item" do
    start = JSON.parse(%({"type":"thinking","thinking":"","signature":"open-"}))
    deltas = JSON.parse(%([{"type":"thinking_delta","thinking":"Let me "},{"type":"thinking_delta","thinking":"think."},{"type":"signature_delta","signature":"sig_"},{"type":"signature_delta","signature":"end"}])).as_a
    response = MND.decode(MND.reply([MND.block(0, start, deltas)]))
    response.choice.size.should eq(1)
    reasoning = response.choice[0].reasoning || raise "reasoning"
    reasoning.text.should eq("Let me think.")
    reasoning.redacted?.should be_false
    response.choice[0].native_item.should eq(JSON.parse(%({"type":"thinking","thinking":"Let me think.","signature":"open-sig_end"})))
  end

  it "keeps redacted thinking as a native redacted block" do
    item = JSON.parse(%({"type":"redacted_thinking","data":"redacted_blob"}))
    response = MND.decode(MND.reply([MND.block(0, item)]))
    response.choice.size.should eq(1)
    reasoning = response.choice[0].reasoning || raise "reasoning"
    reasoning.text.should be_empty
    reasoning.redacted?.should be_true
    response.choice[0].native_item.should eq(item)
  end

  it "decodes and replays unsigned thinking only on the dialect that takes it" do
    item = JSON.parse(%({"type":"thinking","thinking":"plan","signature":""}))
    [{MND::A::Wire::Dialects::ANTHROPIC, "claude-sonnet-4-6", false}, {MND::A::Wire::Dialects::MOONSHOT, "kimi-k2.6", true}].each do |dialect, model, kept|
      wire = MND.wire(dialect, model)
      [false, true].each do |streamed|
        frames = streamed ? MND.reply([MND.block(0, item)], "max_tokens") : [MND.whole([item], "max_tokens")]
        response = MND.decode(frames, streamed, wire)
        response.choice[0].native_item.nil?.should eq(!kept)
        sent = MND.sent(response, wire)["messages"][1]["content"][0]
        sent.should eq(kept ? item : JSON.parse(%({"type":"text","text":"plan"})))
      end
    end
  end

  it "preserves invented items and fields through both decode modes and replay" do
    invented = JSON.parse(%({"type":"frobnicate","payload":{"x":1}}))
    text = JSON.parse(%({"type":"text","text":"hi","sparkle":true}))
    [false, true].each do |streamed|
      frames = streamed ? MND.reply([MND.block(0, invented), MND.block(1, text)]) : [MND.whole([invented, text])]
      response = MND.decode(frames, streamed)
      MND.sent(response)["messages"][1]["content"].should eq(JSON::Any.new([invented, text]))
      response.message.try(&.origin.try(&.response_id)).should eq("msg_1")
    end
  end
end
