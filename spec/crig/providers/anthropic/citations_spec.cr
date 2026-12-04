require "../../../support/anthropic_native"

describe "Messages citations in native saved history" do
  it "preserves text citations through actual decoding, storage and replay" do
    item = JSON.parse(%({"type":"text","text":"the grass is green","citations":[{"type":"char_location","cited_text":"The grass is green.","document_index":0,"start_char_index":0,"end_char_index":20}]}))
    response = AnthropicNative.decode([item])
    response.choice.first.text.not_nil!.citations.size.should eq(1)
    MessagesNativeHistory.sent(response)["messages"][1]["content"][0].should eq(item)
  end

  it "retains unknown citation data while excluding it from the canonical projection" do
    item = JSON.parse(%({"type":"text","text":"bad citation","citations":[{"type":"future_citation","cited_text":"bad"}]}))
    response = AnthropicNative.decode([item])
    response.choice.first.text.not_nil!.citations.should be_empty
    MessagesNativeHistory.sent(response)["messages"][1]["content"][0].should eq(item)
  end

  it "leaves plain text without legacy citation sidecars" do
    response = AnthropicNative.decode([JSON.parse(%({"type":"text","text":"hello"}))])
    response.choice.first.text.not_nil!.citations.should be_empty
    response.choice.first.text.not_nil!.native.should_not be_nil
    response.choice.first.text.not_nil!.text.should eq("hello")
  end
end
