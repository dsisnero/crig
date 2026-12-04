require "../../spec_helper"
require "../../support/history_parity"

private alias PC = Crig::Completion
private alias PH = Crig::Completion::History
private alias PP = HistoryParity

describe "history policy boundaries" do
  it "renders tools canonically without inventing answers when tools are absent" do
    block = PC::AssistantContent.tool_call("c1", "lookup", JSON.parse(%({"z":2,"a":1})))
    history = [PP.turn([block]), PC::Message.user([PP.result("orphan", "drop"), PP.result("c1", "done")]), PP.turn([PP.call("c2")])]
    adapted = PH.adapt_for(history, PP::Target.new, PH::Request.new(tools: false))
    PP.parts(adapted[0]).should eq([PC::AssistantContent.text(%([called tool lookup with {"a":1,"z":2}]))])
    adapted[1].should eq(PC::Message.user("[tool lookup result] done"))
    adapted.size.should eq(3)
    PP.parts(adapted[2]).should eq([PC::AssistantContent.text("[called tool lookup with {}]")])
  end

  it "places later system text according to each policy" do
    history = [PC::Message.system("lead"), PC::Message.user("q"), PC::Message.system("steer"), PP.turn([PC::AssistantContent.text("a")])]
    target = PP::Target.new
    target.policy = PH::LaterSystem::Leading
    PH.adapt(history, target).should eq([PC::Message.system("lead\n\nsteer"), history[1], history[3]])
    target.policy = PH::LaterSystem::UserText
    PH.adapt(history, target).should eq([history[0], PC::Message.user([PC::UserContent.text("q"), PC::UserContent.text("steer")]), history[3]])
  end

  it "joins same-role turns across held systems and clears conflicting origins" do
    target = PP::Target.new
    target.alternate = true
    history = [PP.turn([PC::AssistantContent.text("one")]), PC::Message.system("steer"), PP.turn([PC::AssistantContent.text("two")], "model-b")]
    adapted = PH.adapt(history, target)
    adapted.size.should eq(2)
    adapted[0].origin.should be_nil
    PP.parts(adapted[0]).should eq([PC::AssistantContent.text("one"), PC::AssistantContent.text("two")])
    adapted[1].should eq(history[1])
  end

  it "rebuilds edited blocks under only the identity keys the target permits" do
    target = PP::Target.new
    target.slotted = true
    current = PC::AssistantContent.text("original").with_native(JSON.parse(%({"id":"msg","secret":"payload"})))
    text = current.text || raise "text"
    text.text = "edited"
    edited = PC::AssistantContent.new(PC::AssistantContent::Kind::Text, text: text)
    ids = Crig::Providers::Internal::WireIds.for_target([] of PC::Message, target, "model-a")
    replay = edited.replay(target, ids)
    replay.kind.identity?.should be_true
    replay.identity.should eq({"id" => JSON::Any.new("msg")})
    replay.item.should be_nil
  end

  it "adapts a request through its target without mutating the original or losing options" do
    request = PC::Request::CompletionRequest.new(chat_history: [PC::Message.user(PC::UserContent.image_url("https://example.invalid/a.png"))], model: "text-only", options: PC::Options::GenerationOptions.new(seed: 42_i64))
    adapted = request.replayable_to(PP::Target.new)
    adapted.chat_history.should eq([PC::Message.user(PH::USER_IMAGE_OMITTED)])
    adapted.options.should eq(request.options)
    request.chat_history[0].content[0].as(PC::UserContent).kind.image?.should be_true
  end
end

describe "context-bound history" do
  it "rebuilds items under a different context unless the provider drops them itself" do
    target = PP::Target.new
    target.context_bound = true
    origin = PP.origin
    origin.context = PC::Fingerprint.of("old context")
    block = PC::AssistantContent.text("answer").with_native(JSON.parse(%({"id":"native"})))
    history = [PC::Message.assistant(PC::AssistantMessage.new([block], origin))]
    request = PC::Request::CompletionRequest.new(chat_history: history)
    rebuilt = request.replayable_to(target)
    PP.parts(rebuilt.chat_history[0]).first.native_item.should be_nil
    target.drop_unbound = true
    retained = request.replayable_to(target)
    PP.parts(retained.chat_history[0]).first.native_item.should eq(block.native_item)
  end
end

describe "replay identity boundaries" do
  it "rebuilds non-object native payloads when spelling a call-id slot" do
    target = PP::Target.new
    target.slotted = true
    block = PP.call("c1").with_native(JSON::Any.new("primitive"))
    ids = Crig::Providers::Internal::WireIds.for_target([PP.turn([block])], target, "model-a")
    block.replay(target, ids).item.should eq(JSON.parse(%({"id":"c1"})))
  end

  it "distinguishes local and provider identities with the same spelling" do
    target = PP::Target.new
    function = PC::ToolFunction.new("lookup", JSON.parse("{}"))
    provider = PC::ToolCall.from_wire("same", function)
    local = PC::ToolCall.from_wire("", function)
    parts = [provider, local].map { |call| PC::AssistantContent.new(PC::AssistantContent::Kind::ToolCall, tool_call: call) }
    results = [provider, local].map { |call| PC::UserContent.new(PC::UserContent::Kind::ToolResult, tool_result: call.result([PC::ToolResultContent.text("ok")])) }
    history = [PP.turn(parts), PC::Message.user(results)]
    ids = Crig::Providers::Internal::WireIds.for_target(history, target, "model-a")
    ids.of(provider.id).should eq("same")
    ids.of(local.id).should eq("tool-0")
    ids.spell(provider.id).should eq("same")
    ids.spell(local.id).should eq("tool-0")
    ids.spell(PC::ToolCall.from_wire("outside", function).id).should eq("outside")
    adapted = PH.adapt(history, target)
    adapted.last.content.size.should eq(2)
    adapted.last.content.map(&.as(PC::UserContent).tool_result.try(&.call.local?)).should eq([false, true])
  end
  it "turns an empty normalized provider id into a local identity and pairs its result" do
    target = PP::Target.new
    target.erase_bad = true
    history = [PP.turn([PP.call("bad")], "model-b"), PC::Message.user([PP.result("bad", "ok")])]
    adapted = PH.adapt(history, target)
    call = PP.parts(adapted[0]).first.tool_call || raise "call"
    call.id.local?.should be_true
    result = adapted[1].content.first.as(PC::UserContent).tool_result || raise "result"
    result.call.should eq(call.id)
    result.call.local?.should be_true
  end
end
