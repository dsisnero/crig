require "../../../support/anthropic_native"

describe "Messages native reasoning provenance" do
  it "replays signed and redacted thinking on its own route and canonicalizes foreign reasoning" do
    items = JSON.parse(%([{"type":"thinking","thinking":"weigh it","signature":"sig"},{"type":"redacted_thinking","data":"opaque"}])).as_a
    response = AnthropicNative.decode(items)
    response.message.not_nil!.origin.not_nil!.api.to_s.should eq("anthropic.messages")
    MessagesNativeHistory.sent(response)["messages"][1]["content"].should eq(JSON::Any.new(items))
    foreign = AnthropicNative.wire(dialect: AnthropicNative::A::Wire::Dialects::MOONSHOT)
    sent = MessagesNativeHistory.sent(response, foreign)["messages"][1]["content"]
    sent.should eq(JSON.parse(%([{"type":"text","text":"weigh it"}])))
  end
end
