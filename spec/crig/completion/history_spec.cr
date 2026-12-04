require "../../spec_helper"
require "../../support/history_parity"

private alias HP = HistoryParity
private alias HC = Crig::Completion
private alias HH = Crig::Completion::History

describe "target-aware history (pinned completion/history/tests.rs)" do
  it "rebuilds only canonical fields for another model" do
    reason = HC::AssistantContent.reasoning("thinking").with_native(JSON.parse(%({"type":"thinking","signature":"sig"})))
    redacted = HC::AssistantContent.new(HC::AssistantContent::Kind::Reasoning, reasoning: HC::Reasoning.new("", redacted: true)).with_native(JSON.parse(%({"type":"redacted_thinking","data":"x"})))
    text = HC::AssistantContent.text("answer").with_native(JSON.parse(%({"id":"msg_1"})))
    history = [HP.turn([reason, redacted, HC::AssistantContent.reasoning("  "), HP.hosted("web_search_call", "ws_1"), text, HP.call("c|1")], "model-b")]
    adapted = HH.adapt(history, HP::Target.new)
    HP.parts(adapted[0]).should eq([HC::AssistantContent.text("thinking"), HC::AssistantContent.text("answer"), HP.call("c_1")])
  end

  it "uses the request model override to decide image input" do
    history = [HC::Message.user(HC::UserContent.image_url("https://example.invalid/a.png"))]
    HH.adapt(history, HP::Target.new).should eq(history)
    HH.adapt_for(history, HP::Target.new, HH::Request.new(model: "text-only")).should eq([HC::Message.user(HH::USER_IMAGE_OMITTED)])
  end

  it "keeps stored-conversation leading results and drops later orphans" do
    history = [HC::Message.user([HP.result("held", "kept")]), HP.turn([HP.call("c1")]), HC::Message.user([HP.result("gone", "stale"), HP.result("c1", "one")])]
    HH.adapt_for(history, HP::Target.new, HH::Request.new(stored: true)).should eq([history[0], history[1], HC::Message.user([HP.result("c1", "one")])])
  end

  it "keeps normalized colliding ids distinct and pairs their results" do
    target = HP::Target.new
    target.narrow = true
    adapted = HH.adapt([HP.turn([HP.call("abc-1"), HP.call("abc-2")], "model-b"), HC::Message.user([HP.result("abc-1", "one"), HP.result("abc-2", "two")])], target)
    ids = HP.parts(adapted[0]).compact_map(&.tool_call).map(&.id)
    ids.size.should eq(2)
    ids[0].should_not eq(ids[1])
    ids.all? { |id| id.wire.size == 3 }.should be_true
    adapted[1].content.map(&.as(HC::UserContent).tool_result.try(&.call)).should eq(ids)
  end

  it "places results before the text of adjacent user messages" do
    history = [HC::Message.user("q"), HP.turn([HP.call("c1")]), HC::Message.user("and also"), HC::Message.user([HP.result("c1", "done")])]
    HH.adapt(history, HP::Target.new)[2..].should eq([HC::Message.user([HP.result("c1", "done"), HC::UserContent.text("and also")])])
  end

  it "holds system messages between results and user text" do
    history = [HC::Message.user("q"), HP.turn([HP.call("c1")]), HC::Message.system("steer"), HC::Message.user([HP.result("c1", "done"), HC::UserContent.text("and then")])]
    HH.adapt(history, HP::Target.new)[2..].should eq([HC::Message.user([HP.result("c1", "done")]), HC::Message.system("steer"), HC::Message.user("and then")])
  end

  it "pairs results split by a system message" do
    history = [HC::Message.user("q"), HP.turn([HP.call("c1"), HP.call("c2")]), HC::Message.user([HP.result("c1", "one")]), HC::Message.system("steer"), HC::Message.user([HP.result("c2", "two")]), HC::Message.user("and then")]
    HH.adapt(history, HP::Target.new)[2..].should eq([HC::Message.user([HP.result("c1", "one"), HP.result("c2", "two")]), HC::Message.system("steer"), HC::Message.user("and then")])
  end

  it "drops leading assistant turns with their results for user-first wires" do
    target = HP::Target.new
    target.user_first = true
    history = [HC::Message.system("be brief"), HP.turn([HP.call("c1")]), HC::Message.user([HP.result("c1", "done"), HC::UserContent.text("next")]), HP.turn([HC::AssistantContent.text("ok")])]
    HH.adapt(history, target).should eq([history[0], HC::Message.user("next"), history[3]])
    HH.adapt(history, HP::Target.new).size.should eq(4)
  end

  it "drops failed turns and their results and supplies error answers for missing calls" do
    history = [HC::Message.user("q"), HP.turn([HP.call("bad")], stop: HC::StopReason.error("failed")), HC::Message.user([HP.result("bad", "ignore"), HC::UserContent.text("next")]), HP.turn([HP.call("waiting")])]
    adapted = HH.adapt(history, HP::Target.new)
    adapted[0].should eq(HC::Message.user([HC::UserContent.text("q"), HC::UserContent.text("next")]))
    missing = adapted.last.content.first.as(HC::UserContent).tool_result || raise "result"
    missing.call.wire.should eq("waiting")
    missing.error?.should be_true
    missing.content.should eq([HC::ToolResultContent.text("No result provided")])
  end

  it "keeps same-model items, but drops unmatched dependent and hosted items" do
    target = HP::Target.new
    target.paired = true
    reasoning = HC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"type":"reasoning"})))
    answer = HC::AssistantContent.text("answer").with_native(JSON.parse(%({"type":"message"})))
    history = [HC::Message.user("q"), HP.turn([reasoning, HC::AssistantContent.text(" "), HP.hosted("server_use", "s1"), HP.hosted("server_result", "s1"), HP.hosted("server_use", "s2"), reasoning, answer, reasoning, HC::AssistantContent.text("rebuilt")])]
    HP.parts(HH.adapt(history, target)[1]).should eq([HP.hosted("server_use", "s1"), HP.hosted("server_result", "s1"), reasoning, answer, HC::AssistantContent.text("rebuilt")])
  end

  it "pairs hosted uses with results in later turns" do
    target = HP::Target.new
    target.paired = true
    history = [HC::Message.user("q"), HP.turn([HP.hosted("server_use", "s1"), HP.call("c1")]), HC::Message.user([HP.result("c1", "done")]), HP.turn([HP.hosted("server_result", "s1"), HC::AssistantContent.text("a")]), HC::Message.user("next")]
    adapted = HH.adapt(history, target)
    HP.parts(adapted[1]).should eq(HP.parts(history[1]))
    HP.parts(adapted[3]).should eq(HP.parts(history[3]))
  end

  it "retains a renamed current item only when its id has a slot" do
    block = HP.call("functions.f:0").with_native(JSON.parse(%({"id":"functions.f:0","x":1})))
    history = [HC::Message.user("q"), HP.turn([block]), HC::Message.user([HP.result("functions.f:0", "one")]), HP.turn([block]), HC::Message.user([HP.result("functions.f:0", "two")])]
    [false, true].each do |slotted|
      target = HP::Target.new
      target.slotted = slotted
      renamed = HP.parts(HH.adapt(history, target)[3]).first
      renamed.tool_call.try(&.id).should_not eq("functions.f:0")
      renamed.native_item.should eq(slotted ? block.native_item : nil)
    end
  end
end
