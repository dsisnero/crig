require "../../../spec_helper"

private def native_call(arguments : JSON::Any) : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.tool_call("call_1", "lookup", arguments)
end

describe "native block lifecycle (v0.44 completion/message/native/tests.rs)" do
  it "keeps fingerprints and native items through a serde round trip" do
    arguments = JSON.parse(%({"zeta":1,"alpha":{"y":0.1,"x":[2.7182818284591,1e-7]}}))
    block = native_call(arguments).with_native(JSON.parse(%({"type":"function_call","id":"fc_1"})))
    loaded = Crig::Completion::AssistantContent.from_json(block.to_json)
    loaded.fingerprint.should eq(block.fingerprint)
    loaded.native_item.should eq(block.native_item)
    loaded.native_item.should_not be_nil
  end

  it "keeps an item current when a store writes whole numbers as integers" do
    block = native_call(JSON.parse(%({"limit":20.0,"scale":0.5})))
      .with_native(JSON.parse(%({"type":"function_call","id":"fc_1"})))
    loaded = Crig::Completion::AssistantContent.from_json(block.to_json.gsub("20.0", "20"))
    loaded.native_item.should_not be_nil
    Crig::Completion::Fingerprint.of({"scale" => 0.5}).should_not eq(Crig::Completion::Fingerprint.of({"scale" => 1}))
  end

  it "loads unreadable native metadata canonically" do
    ["1234", %("not hex"), "null"].each do |fingerprint|
      block = Crig::Completion::AssistantContent.from_json(%({"type":"text","text":"hi","native":{"item":{"id":"msg_1"},"fingerprint":#{fingerprint}}}))
      block.should eq(Crig::Completion::AssistantContent.text("hi"))
    end
    current = Crig::Completion::AssistantContent.text("hi").with_native(JSON.parse(%({"id":"msg_1"})))
    Crig::Completion::AssistantContent.from_json(current.to_json).should eq(current)
  end

  it "does not attach a separate native item to opaque content" do
    opaque = Crig::Completion::AssistantContent.opaque(Crig::Completion::Opaque.new(JSON.parse(%({"type":"web_search_call","id":"ws_1"})), true))
    opaque.with_native(JSON.parse(%({"ignored":true}))).should eq(opaque)
    opaque.native_item.should be_nil
    Crig::Completion::AssistantContent.from_json(opaque.to_json).should eq(opaque)
    opaque.answer?.should be_false
    opaque.blank?.should be_false
  end

  it "serializes assistant provenance flat under its role" do
    turn = Crig::Completion::AssistantMessage.new([Crig::Completion::AssistantContent.text("hi")])
      .with_origin(Crig::Completion::Origin.new("anthropic.messages", "anthropic", "claude"))
      .with_stop(Crig::Completion::StopReason.error("refused"))
    value = JSON.parse(Crig::Completion::Message.assistant(turn).to_json)
    value.should eq(JSON.parse(%({"role":"assistant","content":[{"type":"text","text":"hi"}],"origin":{"api":"anthropic.messages","provider":"anthropic","model":"claude"},"stop":{"error":"refused"}})))
    Crig::Completion::Message.from_json(value.to_json).assistant_turn.should eq(turn)
  end

  it "invalidates an edited block but retains its stale identity" do
    current = Crig::Completion::AssistantContent.text("hi").with_native(JSON.parse(%({"id":"msg_1"})))
    text = current.text || raise "missing text"
    text.text = "edited"
    edited = Crig::Completion::AssistantContent.new(Crig::Completion::AssistantContent::Kind::Text, text: text)
    edited.native_item.should be_nil
    edited.stale_item.should eq(current.native_item)
    edited.canonical.text.try(&.native).should be_nil
    current.native_item.should_not be_nil
  end

  it "uses the versioned canonical projection rather than stored metadata" do
    block = native_call(JSON.parse(%({"x":1})))
    block.fingerprint.should eq(Crig::Completion::Fingerprint.of(JSON.parse(%(["v1","call","call_1","lookup",{"x":1},null]))))
    Crig::Completion::AssistantContent.text("hi").with_native(JSON.parse(%({"vendor":1}))).fingerprint.should eq(Crig::Completion::Fingerprint.of(["v1", "text", "hi"]))
    first = Crig::Completion::AssistantContent.tool_call("", "lookup", JSON.parse("{}"))
    second = Crig::Completion::AssistantContent.tool_call("", "lookup", JSON.parse("{}"))
    first.fingerprint.should eq(second.fingerprint)
    Crig::Completion::AssistantContent.from_json(first.to_json).fingerprint.should eq(first.fingerprint)
  end

  it "preserves native metadata on each concrete canonical block" do
    blocks = [Crig::Completion::AssistantContent.text("hi"), native_call(JSON.parse("{}")), Crig::Completion::AssistantContent.reasoning("think"), Crig::Completion::AssistantContent.image_base64("YWJj", Crig::Completion::ImageMediaType::PNG)]
    blocks.each do |block|
      current = block.with_native(JSON.parse(%({"id":"item"})))
      loaded = Crig::Completion::AssistantContent.from_json(current.to_json)
      loaded.native_item.should eq(current.native_item)
      loaded.canonical.native_item.should be_nil
    end
  end

  it "keeps blank native text and redacted reasoning only while current" do
    blank = Crig::Completion::AssistantContent.text("  ")
    blank.answer?.should be_false
    blank.blank?.should be_true
    blank.with_native(JSON.parse(%({"id":"empty"}))).blank?.should be_false
    redacted = Crig::Completion::AssistantContent.new(Crig::Completion::AssistantContent::Kind::Reasoning, reasoning: Crig::Completion::Reasoning.new("", redacted: true))
    redacted.blank?.should be_true
    redacted.with_native(JSON.parse(%({"type":"redacted_thinking"}))).blank?.should be_false
  end
  it "round trips native metadata on standalone text, calls and images" do
    item = JSON.parse(%({"id":"native"}))
    text = Crig::Completion::AssistantContent.text("hi").with_native(item).text || raise "text"
    Crig::Completion::Text.from_json(text.to_json).should eq(text)
    call = native_call(JSON.parse("{}")).with_native(item).tool_call || raise "call"
    Crig::Completion::ToolCall.from_json(call.to_json).should eq(call)
    image = Crig::Completion::AssistantContent.image_base64("YWJj").with_native(item).image || raise "image"
    Crig::Completion::Image.from_json(image.to_json).should eq(image)
  end

  it "preserves turn metadata through content replacement, rollback and abort" do
    origin = Crig::Completion::Origin.new("openai.chat", "openai", "requested")
    call = native_call(JSON.parse("{}"))
    turn = Crig::Completion::AssistantMessage.rolled_back(origin, [call])
    turn.tool_calls.should eq([call.tool_call])
    turn.stop.should eq(Crig::Completion::StopReason.tool_use)
    replaced = turn.with_content([Crig::Completion::AssistantContent.text("hi")])
    replaced.origin.should eq(origin)
    replaced.stop.should eq(turn.stop)
    aborted = Crig::Completion::AssistantMessage.aborted(origin, [call], "cancelled")
    aborted.stop.should eq(Crig::Completion::StopReason.aborted("cancelled"))
    Crig::Completion::AssistantMessage.from_json(aborted.to_json).should eq(aborted)
  end
end
