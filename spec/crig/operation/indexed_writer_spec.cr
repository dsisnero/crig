require "../../spec_helper"

private alias IWBlock = Crig::Operation::Block
private alias IWOut = Crig::Wire::Out(Crig::Operation::Completion, Crig::Streaming::StreamEvent, Crig::Operation::Finish, Crig::Operation::Turn)
private alias IWShared = Crig::Wire::Shared(Crig::Operation::Completion, Crig::Streaming::StreamEvent, Crig::Operation::Finish, Crig::Operation::Turn)

private def indexed_reply
  Crig::Wire::Reply.new(provider: "openai", raw: JSON.parse("{}"))
end

private def indexed_shared
  IWShared.new(Crig::Operation::Turn.new(Crig::Completion::Origin.new("openai.responses", "openai", "gpt-4o"), wire: true, call_id_slot: "/call_id"))
end

private def indexed_take(shared : IWShared)
  events = [] of Crig::Streaming::StreamEvent
  while item = shared.items.shift?
    event = item.event || raise "expected event"
    shared.fold.absorb(event)
    events << event
  end
  events
end

private def indexed_finish(shared : IWShared)
  indexed_take(shared)
  shared.fold.finish(shared.end_value || Crig::Operation::Finish.new, indexed_reply)
end

describe "indexed completion writer (v0.44 operation/completion.rs)" do
  it "retains complete native blocks and orders final choice by wire index" do
    shared = indexed_shared
    writer = IWOut.new(shared)
    writer.order_by_index
    writer.open(8_u64, IWBlock.text, JSON.parse(%({"type":"message","id":"later"})))
    writer.whole(2_u64, IWBlock.reasoning, JSON.parse(%({"type":"reasoning","id":"first","encrypted_content":"cipher"})), "plan")
    writer.push(8_u64, "later")
    writer.finish(8_u64)
    writer.end(Crig::Operation::Finish.new)
    events = indexed_take(shared)
    events.select(&.event.text?).map(&.text).should eq(["later"])
    choice = shared.fold.snapshot
    choice.map(&.kind.to_s).should eq(%w[Reasoning Text])
    choice[0].native_item.try(&.["encrypted_content"].as_s).should eq("cipher")
    choice[1].native_item.try(&.["id"].as_s).should eq("later")
    Crig::Streaming::Transcript.parse(JSON.parse(events.map { |event| Crig::Streaming::Item(Crig::Streaming::StreamEvent).event(event) }.to_json)).size.should eq(events.size)
  end

  it "edits closed native items both before and after their end is consumed" do
    shared = indexed_shared
    writer = IWOut.new(shared)
    writer.whole(0_u64, IWBlock.text, JSON.parse(%({"id":"a"})), "hi")
    writer.edit(0_u64) { |item| item.as_h["queued"] = JSON::Any.new(true); item }
    indexed_take(shared)
    writer.edit(0_u64) { |item| item.as_h["taken"] = JSON::Any.new(true); item }
    shared.fold.snapshot[0].native_item.should eq(JSON.parse(%({"id":"a","queued":true,"taken":true})))
  end

  it "canonicalizes every later block after an incomplete item" do
    shared = indexed_shared
    writer = IWOut.new(shared)
    writer.open(0_u64, IWBlock.text, JSON.parse(%({"id":"incomplete"})))
    writer.push(0_u64, "partial")
    writer.close(0_u64)
    writer.whole(1_u64, IWBlock.text, JSON.parse(%({"id":"later"})), "answer")
    writer.whole(2_u64, IWBlock.opaque(true), JSON.parse(%({"type":"web_search_call"})), "")
    indexed_take(shared)
    choice = shared.fold.snapshot
    choice.map(&.native_item).should eq([nil, nil, nil])
    choice[2].opaque.try(&.replay?).should be_false
  end

  it "keeps opaque data but disables replay on incomplete closure" do
    shared = indexed_shared
    writer = IWOut.new(shared)
    item = JSON.parse(%({"type":"future","id":"opaque"}))
    writer.open(0_u64, IWBlock.opaque(true), item)
    writer.close(0_u64)
    writer.end(Crig::Operation::Finish.new)
    response = indexed_finish(shared)
    response.choice[0].opaque.try(&.item).should eq(item)
    response.choice[0].opaque.try(&.replay?).should be_false
  end

  it "strips native items from a partial even when item ends were consumed" do
    shared = indexed_shared
    writer = IWOut.new(shared)
    writer.whole(0_u64, IWBlock.text, JSON.parse(%({"id":"msg"})), "hi")
    writer.whole(1_u64, IWBlock.opaque(true), JSON.parse(%({"type":"future"})), "")
    indexed_take(shared)
    partial = shared.fold.partial(nil, indexed_reply)
    partial.choice[0].native_item.should be_nil
    partial.choice[1].opaque.try(&.replay?).should be_false
    shared.fold.snapshot[0].native_item.should_not be_nil
  end

  it "restates final text without repeating deltas and keeps the first lead" do
    shared = indexed_shared
    writer = IWOut.new(shared)
    writer.order_by_index
    writer.open(5_u64, IWBlock.text, JSON.parse(%({"id":"lead"})))
    writer.lead(5_u64)
    writer.push(5_u64, "old")
    writer.restate(5_u64, "final")
    writer.finish(5_u64)
    writer.open(0_u64, IWBlock.text, JSON.parse(%({"id":"other"})))
    writer.lead(0_u64)
    writer.push(0_u64, "other")
    writer.finish_open
    events = indexed_take(shared)
    events.select(&.event.text?).map(&.text).should eq(["old", "other"])
    shared.fold.snapshot.map { |block| block.text.try(&.text) }.should eq(["final", "other"])
  end

  it "streams held arguments once a name arrives and keeps that first name" do
    shared = indexed_shared
    writer = IWOut.new(shared)
    writer.fragment(0_u64, Crig::Operation::CallFragment.new(id: "call_1", arguments: "{\"q\":"))
    shared.items.should be_empty
    writer.fragment(0_u64, Crig::Operation::CallFragment.new(name: "lookup", arguments: "1}"))
    writer.fragment(0_u64, Crig::Operation::CallFragment.new(name: "ignored"))
    writer.edit(0_u64) { |_| JSON.parse(%({"type":"function_call","id":"fc_1"})) }
    writer.finish(0_u64)
    events = indexed_take(shared)
    events.select(&.event.arguments?).map(&.json).join.should eq(%({"q":1}))
    events.first.tool_name.should eq("lookup")
    call = shared.fold.snapshot[0].tool_call || raise "call"
    call.function.name.should eq("lookup")
    call.function.arguments_value.should eq(JSON.parse(%({"q":1})))
    shared.fold.snapshot[0].native_item.try(&.["id"].as_s).should eq("fc_1")
    writer.fragment(1_u64, Crig::Operation::CallFragment.new(id: "call_2", name: "f", arguments: "n"))
    writer.fragment(1_u64, Crig::Operation::CallFragment.new(arguments: "u"))
    writer.fragment(1_u64, Crig::Operation::CallFragment.new(arguments: "ll"))
    indexed_take(shared).select(&.event.arguments?).should be_empty
    writer.fragment(1_u64, Crig::Operation::CallFragment.new(arguments: "{}"))
    writer.finish(1_u64)
    indexed_take(shared).select(&.event.arguments?).map(&.json).should eq(["{}"])
    shared.fold.snapshot[1].tool_call.try(&.function.arguments_value).should eq(JSON.parse("{}"))
  end

  it "keeps malformed calls observable and renames duplicate completed IDs" do
    shared = indexed_shared
    writer = IWOut.new(shared)
    writer.whole(0_u64, IWBlock.call("call_1", "f"), JSON.parse(%({"id":"first"})), %({"x":))
    writer.whole(1_u64, IWBlock.call("call_1", "f"), JSON.parse(%({"id":"second"})), "{}")
    writer.whole(2_u64, IWBlock.call("call_1", "f", local: true), JSON.parse(%({"id":"local"})), "{}")
    indexed_take(shared)
    first, second = shared.fold.snapshot.map { |block| block.tool_call || raise "call" }
    first.function.invalid_arguments.should eq(%({"x":))
    second.local?.should be_true
    second.id.should_not eq(first.id)
    shared.fold.snapshot[1].native_item.should be_nil
    shared.fold.snapshot[2].tool_call.try(&.id).should eq("call_1")
    shared.fold.snapshot[2].tool_call.try(&.local?).should be_true
    shared.fold.snapshot[2].native_item.try(&.["id"].as_s).should eq("local")
  end

  it "routes indexless fragments and handles complete and incomplete index reuse" do
    shared = indexed_shared
    writer = IWOut.new(shared)
    writer.fragment(nil, Crig::Operation::CallFragment.new(id: "a", name: "f", arguments: "{\"a\":"))
    writer.fragment(nil, Crig::Operation::CallFragment.new(arguments: "1}"))
    writer.fragment(7_u64, Crig::Operation::CallFragment.new(id: "b", name: "f", arguments: "{}"))
    writer.fragment(7_u64, Crig::Operation::CallFragment.new(id: "c", name: "f", arguments: "{"))
    writer.fragment(7_u64, Crig::Operation::CallFragment.new(id: "d", name: "f", arguments: "{}"))
    writer.finish_open
    indexed_take(shared)
    shared.fold.snapshot.map { |block| block.tool_call.try(&.id) }.should eq(%w[a b c d])
    shared.fold.snapshot[2].tool_call.try(&.function.invalid_arguments).should eq("{")
  end

  it "uses announced arguments only until fragments arrive and drops nameless calls" do
    shared = indexed_shared
    writer = IWOut.new(shared)
    writer.fragment(0_u64, Crig::Operation::CallFragment.new(id: "a", name: "f"))
    writer.announce(0_u64, JSON.parse(%({"announced":true})))
    writer.finish(0_u64)
    writer.fragment(1_u64, Crig::Operation::CallFragment.new(id: "b", name: "f", arguments: "{}"))
    writer.announce(1_u64, JSON.parse(%({"ignored":true})))
    writer.finish(1_u64)
    writer.fragment(2_u64, Crig::Operation::CallFragment.new(id: "nameless", arguments: "{}"))
    writer.finish(2_u64)
    writer.whole(3_u64, IWBlock.call("space", " "), JSON::Any.new(nil), "{}")
    indexed_take(shared)
    calls = shared.fold.snapshot.map { |block| block.tool_call || raise "call" }
    calls.size.should eq(3)
    calls[2].function.name.should eq(" ")
    calls[0].function.arguments_value.should eq(JSON.parse(%({"announced":true})))
    calls[1].function.arguments_value.should eq(JSON.parse("{}"))
  end

  it "finishes boundaryless runs and marks calls left open at the reply end" do
    shared = indexed_shared
    writer = IWOut.new(shared)
    first = writer.run(IWBlock.text, "a")
    writer.run(IWBlock.text, "b").should eq(first)
    writer.run(IWBlock.reasoning, "plan").should_not eq(first)
    writer.end_run
    writer.fragment(0_u64, Crig::Operation::CallFragment.new(id: "a", name: "f", arguments: "{}"))
    writer.end(Crig::Operation::Finish.new(reason: Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop)))
    response = indexed_finish(shared)
    response.choice[0].text.try(&.text).should eq("ab")
    response.error.should eq("the provider ended the reply with a tool call it never finished")
  end

  it "rejects writes to closed or wrong-kind items and duplicate opens" do
    shared = indexed_shared
    writer = IWOut.new(shared)
    writer.open(0_u64, IWBlock.opaque(true), JSON.parse("{}"))
    expect_raises(Crig::ProviderError, /opened item 0 twice/) { writer.open(0_u64, IWBlock.text, JSON.parse("{}")) }
    expect_raises(Crig::ProviderError, /opaque item/) { writer.push(0_u64, "x") }
    writer.finish(0_u64)
    expect_raises(Crig::ProviderError, /not open/) { writer.push(0_u64, "x") }
    writer.fresh_index.should be >= Crig::Operation::AUTO_INDEX
  end

  it "keeps whole content native and emits a named start with transcript-safe opaque ends" do
    shared = indexed_shared
    writer = IWOut.new(shared)
    call = Crig::Completion::AssistantContent.tool_call("a", "lookup", JSON.parse("{}"))
      .with_native(JSON.parse(%({"type":"function_call","id":"fc"})))
    writer.content(call)
    writer.content(Crig::Completion::AssistantContent.opaque(Crig::Completion::Opaque.new(JSON.parse(%({"type":"hosted"})), true)))
    writer.end(Crig::Operation::Finish.new)
    events = indexed_take(shared)
    events.first.tool_name.should eq("lookup")
    shared.fold.snapshot[0].native_item.should eq(call.native_item)
    items = events.map { |event| Crig::Streaming::Item(Crig::Streaming::StreamEvent).event(event) }
    Crig::Streaming::Transcript.parse(JSON.parse(items.to_json)).events.should eq(events)
  end

  it "carries image fragments, redacted reasoning and locally assigned call identity" do
    shared = indexed_shared
    writer = IWOut.new(shared)
    image = Crig::Completion::Image.base64("a", Crig::Completion::ImageMediaType::PNG)
    writer.whole(0_u64, IWBlock.image(image), JSON.parse(%({"id":"image"})), "b")
    writer.whole(1_u64, IWBlock.reasoning(true), JSON.parse(%({"id":"reason"})), "masked")
    writer.fragment(2_u64, Crig::Operation::CallFragment.new(name: "f", arguments: "{}"))
    writer.edit(2_u64) { |_| JSON.parse(%({"type":"function_call","id":"no-call-id"})) }
    writer.finish(2_u64)
    writer.whole(3_u64, IWBlock.call("local-id", "f", local: true), JSON::Any.new(nil), "{}")
    indexed_take(shared)
    blocks = shared.fold.snapshot
    blocks[0].image.try(&.data.string_value).should eq("ab")
    blocks[1].reasoning.try(&.redacted?).should be_true
    blocks[1].reasoning.try(&.text).should eq("masked")
    blocks[2].tool_call.try(&.local?).should be_true
    blocks[2].native_item.try(&.["id"].as_s).should eq("no-call-id")
    blocks[3].tool_call.try(&.id).should eq("local-id")
    blocks[3].tool_call.try(&.local?).should be_true
  end

  it "reports open reasoning in a partial and strips native while terminal ends remain queued" do
    shared = indexed_shared
    writer = IWOut.new(shared)
    writer.open(0_u64, IWBlock.reasoning, JSON.parse(%({"id":"reason"})))
    writer.push(0_u64, "thinking")
    indexed_take(shared)
    partial = shared.fold.partial(nil, indexed_reply)
    partial.choice.first.reasoning.try(&.text).should eq("thinking")
    partial.choice.first.native_item.should be_nil
    writer.finish(0_u64)
    writer.whole(1_u64, IWBlock.text, JSON.parse(%({"id":"answer"})), "answer")
    writer.end(Crig::Operation::Finish.new)
    shared.fold.partial(shared.end_value, indexed_reply).choice.all? { |block| block.native_item.nil? }.should be_true
    indexed_take(shared)
    shared.fold.snapshot.map(&.native_item).all? { |item| !item.nil? }.should be_true
  end
end
