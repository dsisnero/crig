require "../../spec_helper"
require "../../support/history_parity"

private alias HM = Crig::Completion
private alias HHM = Crig::Completion::History
private alias HPM = HistoryParity

describe "history media and native replay (completion/history/tests.rs)" do
  it "replaces unsendable media with exact placeholders or document text" do
    target = HPM::Target.new
    target.inline_only = true
    url = HM::Image.url("https://example.invalid/a.png")
    result = HM::ToolResult.new(Crig::Completion::CallId.from_wire("c1"), "lookup", [HM::ToolResultContent.new(HM::ToolResultContent::Kind::Image, image: url)])
    parts = [HM::UserContent.new(HM::UserContent::Kind::Image, image: url), HM::UserContent.new(HM::UserContent::Kind::Image, image: HM::Image.new(HM::DocumentSourceKind.unknown)), HM::UserContent.audio_base64("SUQz"), HM::UserContent.video_url("https://example.invalid/a.mp4"), HM::UserContent.document_base64("YSxiCjEsMgo=", HM::DocumentMediaType::CSV), HM::UserContent.document_base64("JVBERi0=", HM::DocumentMediaType::PDF), HM::UserContent.new(HM::UserContent::Kind::ToolResult, tool_result: result)]
    adapted = HHM.adapt([HPM.turn([HPM.call("c1")]), HM::Message.user(parts)], target)
    expected_result = HPM.result("c1", HHM::TOOL_IMAGE_OMITTED)
    adapted[1..].should eq([HM::Message.user([expected_result, HM::UserContent.text(HHM::IMAGE_UNSENDABLE), HM::UserContent.text(HHM::AUDIO_UNSENDABLE), HM::UserContent.text(HHM::VIDEO_UNSENDABLE), HM::UserContent.text("a,b\n1,2\n"), HM::UserContent.text(HHM::DOCUMENT_UNSENDABLE)])])
  end

  it "normalizes raw inline images and sniffs JPEG and PNG media types" do
    target = HPM::Target.new
    target.inline_only = true
    history = [HM::Message.user([HM::UserContent.image_raw(Bytes[0xff, 0xd8, 0xff, 0xe0]), HM::UserContent.image_base64("iVBORw0KGgoAAAANSUhEUg==")])]
    HHM.adapt(history, target).should eq([HM::Message.user([HM::UserContent.image_base64("/9j/4A==", HM::ImageMediaType::JPEG), HM::UserContent.image_base64("iVBORw0KGgoAAAANSUhEUg==", HM::ImageMediaType::PNG)])])
  end

  it "moves result images after the result under the exact attachment heading" do
    target = HPM::Target.new
    target.capabilities = HHM::Accepts.new(tool_result_images: false)
    image = HM::Image.base64("aW1hZ2U=")
    result = HM::ToolResult.new(Crig::Completion::CallId.from_wire("c1"), "lookup", [HM::ToolResultContent.text("shot"), HM::ToolResultContent.new(HM::ToolResultContent::Kind::Image, image: image)])
    history = [HPM.turn([HPM.call("c1")]), HM::Message.user([HM::UserContent.new(HM::UserContent::Kind::ToolResult, tool_result: result)])]
    HHM.adapt(history, target)[1].should eq(HM::Message.user([HPM.result("c1", "shot\n#{HHM::TOOL_IMAGE_ATTACHED}"), HM::UserContent.text(HHM::TOOL_IMAGES_HEADING), HM::UserContent.new(HM::UserContent::Kind::Image, image: image)]))
  end

  it "retains native items after a store sorts nested JSON keys" do
    block = HM::AssistantContent.tool_call("c1", "lookup", JSON.parse(%({"b":1,"a":{"y":2,"x":3}}))).with_native(JSON.parse(%({"type":"function_call","id":"c1"})))
    stored = Crig::JSONUtils.to_canonical_string(JSON.parse(block.to_json))
    HM::AssistantContent.from_json(stored).native_item.should_not be_nil
  end

  it "replays a current local call item with the alias used by its result" do
    target = HPM::Target.new
    target.slotted = true
    block = HPM.call("").with_native(JSON.parse(%({"type":"call","name":"lookup"})))
    call = block.tool_call || raise "call"
    result = HM::UserContent.new(HM::UserContent::Kind::ToolResult, tool_result: call.result([HM::ToolResultContent.text("ok")]))
    history = [HPM.turn([block]), HM::Message.user([result])]
    ids = Crig::Providers::Internal::WireIds.for_target(history, target, "model-a")
    ids.of(call.id).should eq("tool-0")
    replay = block.replay(target, ids)
    replay.kind.item?.should be_true
    replay.item.should eq(JSON.parse(%({"type":"call","name":"lookup","id":"tool-0"})))
    block.native_item.should eq(JSON.parse(%({"type":"call","name":"lookup"})))
  end

  it "keeps context fingerprints stable before and after system placement" do
    history = [HM::Message.system("be brief"), HM::Message.system(" "), HM::Message.user("q"), HPM.turn([HM::AssistantContent.text("a")]), HM::Message.system("steer"), HM::Message.user("next")]
    [HHM::LaterSystem::InPlace, HHM::LaterSystem::Leading].each do |policy|
      target = HPM::Target.new
      target.policy = policy
      before = HM::Request::CompletionRequest.new(chat_history: history)
      after = HM::Request::CompletionRequest.new(chat_history: HHM.adapt(history, target))
      HHM.context_of(before, target, "model-a").should eq(HHM.context_of(after, target, "model-a"))
    end
  end
end
