require "../../spec_helper"

# Characterization of the completion fold's buffered pending-call writer from
# `operation/completion.rs` (upstream #2538, #2617). Upstream exercises these
# contracts through the provider stream decoders (`providers/openai/wire/chat/
# hard_case_tests.rs`); the Crystal decoders are not wired to the v0.43 writer
# yet, so the hard cases are stated at the writer boundary they share.
private def pending_items : Deque(Crig::Streaming::Item(Crig::Streaming::StreamEvent))
  Deque(Crig::Streaming::Item(Crig::Streaming::StreamEvent)).new
end

private def pending_absorb(turn : Crig::Operation::Turn, items : Deque(Crig::Streaming::Item(Crig::Streaming::StreamEvent))) : Nil
  while item = items.shift?
    turn.absorb(item.event.not_nil!)
  end
end

private def pending_reply(provider : String = "openai") : Crig::Wire::Reply
  Crig::Wire::Reply.new(provider: provider)
end

private def pending_calls(response : Crig::Completion::CompletionResponse(JSON::Any)) : Array(Crig::Completion::ToolCall)
  response.choice.compact_map { |part| part.kind.tool_call? ? part.tool_call : nil }
end

private def pending_fragment(
  id : String? = nil,
  item_id : String? = nil,
  name : String? = nil,
  arguments : String? = nil,
) : Crig::Operation::CallFragment
  Crig::Operation::CallFragment.new(id: id, item_id: item_id, name: name, arguments: arguments)
end

private def pending_finish(turn : Crig::Operation::Turn) : Crig::Completion::CompletionResponse(JSON::Any)
  turn.finish(Crig::Operation::Finish.new, pending_reply)
end

describe Crig::Operation::Turn do
  it "opens a buffered call only when its id and name are both known" do
    items = pending_items
    turn = Crig::Operation::Turn.new("openai")

    # The name and argument fragments arrive before the provider's id.
    turn.call_fragment(0, pending_fragment(name: "add", arguments: %({"a":)))
    turn.call_fragment(0, pending_fragment(arguments: "1}"))
    turn.pending_calls.should eq([0])
    turn.pending_name(0).should eq("add")
    turn.pending_id(0).should be_nil
    items.size.should eq(0) # nothing surfaces before the call opens

    turn.call_fragment(0, pending_fragment(id: "call_late"))
    turn.close_pending(items, 0)
    pending_absorb(turn, items)

    calls = pending_calls(pending_finish(turn))
    calls.size.should eq(1)
    calls[0].id.should eq("call_late")
    calls[0].provider.try(&.call_id).should eq("call_late")
    calls[0].function.name.should eq("add")
    calls[0].function.arguments.should eq(JSON.parse(%({"a":1})))
  end

  it "issues a distinct id for each call the provider sent without one" do
    items = pending_items
    turn = Crig::Operation::Turn.new("openai")

    turn.call_fragment(0, pending_fragment(name: "add", arguments: %({"a":1})))
    turn.call_fragment(1, pending_fragment(name: "add", arguments: %({"a":2})))
    turn.close_pending(items, 0)
    turn.close_pending(items, 1)
    pending_absorb(turn, items)

    calls = pending_calls(pending_finish(turn))
    calls.size.should eq(2)
    calls[0].id.empty?.should be_false
    calls[1].id.empty?.should be_false
    calls[0].id.should_not eq(calls[1].id)
    calls[0].provider.should be_nil
    calls[1].provider.should be_nil
    calls[0].function.arguments.should eq(JSON.parse(%({"a":1})))
    calls[1].function.arguments.should eq(JSON.parse(%({"a":2})))
  end

  it "delivers the call a reused index held" do
    items = pending_items
    turn = Crig::Operation::Turn.new("openai")

    turn.call_fragment(0, pending_fragment(id: "call_1", name: "add", arguments: %({"a":1})))
    # The wire reuses the index: the call it held is delivered even with `{}`.
    turn.close_pending(items, 0, Crig::Operation::IfMalformed::EmptyObject)
    turn.call_fragment(0, pending_fragment(id: "call_2", name: "subtract", arguments: %({"a":2})))
    turn.close_pending(items, 0)
    pending_absorb(turn, items)

    calls = pending_calls(pending_finish(turn))
    calls.map { |call| call.provider.try(&.call_id) }.should eq(["call_1", "call_2"])
  end

  it "assembles the arguments of interleaved indices" do
    items = pending_items
    turn = Crig::Operation::Turn.new("openai")

    turn.call_fragment(0, pending_fragment(id: "call_a", name: "add", arguments: %({"a":)))
    turn.call_fragment(1, pending_fragment(id: "call_b", name: "add", arguments: %({"a":)))
    turn.call_fragment(0, pending_fragment(arguments: "1}"))
    turn.call_fragment(1, pending_fragment(arguments: "2}"))
    turn.pending_calls.should eq([0, 1])
    turn.close_pending(items, 0)
    turn.close_pending(items, 1)
    pending_absorb(turn, items)

    assembled = pending_calls(pending_finish(turn)).map do |call|
      {call.provider.try(&.call_id), call.function.arguments}
    end
    assembled.should eq([
      {"call_a", JSON.parse(%({"a":1}))},
      {"call_b", JSON.parse(%({"a":2}))},
    ])
  end

  it "treats an absent argument fragment as no fragment" do
    items = pending_items
    turn = Crig::Operation::Turn.new("openai")

    turn.call_fragment(0, pending_fragment(id: "call_1", name: "add"))
    turn.call_fragment(0, pending_fragment(arguments: nil))
    turn.pending_has_arguments(0).should be_false
    # Some gateways send a literal `null` before the real fragments; the
    # non-blank fragment supersedes it.
    turn.call_fragment(0, pending_fragment(arguments: "null"))
    turn.call_fragment(0, pending_fragment(arguments: %({"a":1})))
    turn.close_pending(items, 0)
    pending_absorb(turn, items)

    calls = pending_calls(pending_finish(turn))
    calls.size.should eq(1)
    calls[0].function.arguments.should eq(JSON.parse(%({"a":1})))
  end

  it "drops only the call whose input never completed" do
    items = pending_items
    turn = Crig::Operation::Turn.new("openai")
    text = turn.open_text
    turn.write_text(items, text, "noting")

    turn.call_fragment(0, pending_fragment(id: "call_whole", name: "record", arguments: %({"note":"first"})))
    turn.call_fragment(1, pending_fragment(id: "call_cut", name: "record", arguments: %({"note":"The)))
    turn.close_pending(items, 0, Crig::Operation::IfMalformed::Drop)
    turn.close_pending(items, 1, Crig::Operation::IfMalformed::Drop)
    turn.end_text(items, text)
    pending_absorb(turn, items)

    response = pending_finish(turn)
    pending_calls(response).map { |call| call.provider.try(&.call_id) }.should eq(["call_whole"])
    response.choice.any? { |part| part.kind.text? && part.text.try(&.text) == "noting" }.should be_true
    turn.pending_calls.should be_empty
  end

  it "refuses a provider id the reply already used" do
    turn = Crig::Operation::Turn.new("openai")

    turn.call_fragment(0, pending_fragment(id: "call_same", name: "add", arguments: %({"a":1})))
    error = expect_raises(Crig::Operation::DuplicateCallId) do
      turn.call_fragment(1, pending_fragment(id: "call_same", name: "add", arguments: %({"a":2})))
    end
    error.call_id.should eq("call_same")
    error.message.should eq("ResponseError: the provider named two tool calls `call_same`")
  end

  it "streams text while a call waits in the buffer for its id" do
    items = pending_items
    turn = Crig::Operation::Turn.new("openai")
    text = turn.open_text
    turn.write_text(items, text, "first ")
    turn.call_fragment(0, pending_fragment(name: "add", arguments: %({"a":1})))
    turn.write_text(items, text, "second")
    turn.call_fragment(0, pending_fragment(id: "call_1"))
    turn.close_pending(items, 0)
    turn.end_text(items, text)

    events = items.map { |item| item.event.not_nil! }
    call_start = events.index do |event|
      event.event.start? && event.part_kind.try(&.tool_call?)
    end
    call_start.should_not be_nil
    texts = events.each_with_index.compact_map do |event, at|
      {at, event.text} if event.event.text?
    end.to_a
    texts.map { |(_, fragment)| fragment }.should eq(["first ", "second"])
    texts.each { |(at, _)| at.should be < call_start.as(Int32) }
  end

  it "uses the arguments the provider announced when no fragment arrives" do
    items = pending_items
    turn = Crig::Operation::Turn.new("openai")

    turn.call_fragment(0, pending_fragment(id: "call_1", name: "add"))
    turn.pending_has_arguments(0).should be_false
    turn.announce_pending(0, JSON.parse(%({"a":1})))
    turn.pending_has_arguments(0).should be_true
    turn.close_pending(items, 0)
    pending_absorb(turn, items)

    calls = pending_calls(pending_finish(turn))
    calls.size.should eq(1)
    calls[0].function.arguments.should eq(JSON.parse(%({"a":1})))
  end

  it "keeps the signature and metadata a buffered call already has" do
    items = pending_items
    turn = Crig::Operation::Turn.new("openai")

    turn.call_fragment(0, pending_fragment(id: "call_1", name: "add", arguments: %({"a":1})))
    turn.decorate_pending("call_1", "sig-1", JSON.parse(%({"p":1})))
    turn.decorate_pending("call_1", "sig-2", JSON.parse(%({"p":2})))
    # A decoration by position states the incoming values.
    turn.decorate_pending_at(0, "sig-3", JSON.parse(%({"q":2})))
    turn.close_pending(items, 0)
    pending_absorb(turn, items)

    calls = pending_calls(pending_finish(turn))
    calls.size.should eq(1)
    calls[0].signature.should eq("sig-3")
    calls[0].additional_params.should eq(JSON.parse(%({"q":2})))
  end

  it "carries a dual-identifier wire's item id onto the call" do
    items = pending_items
    turn = Crig::Operation::Turn.new("openai")

    turn.call_fragment(0, pending_fragment(id: "call_1", item_id: "fc_1", name: "add", arguments: %({"a":1})))
    turn.close_pending(items, 0)
    pending_absorb(turn, items)

    calls = pending_calls(pending_finish(turn))
    calls.size.should eq(1)
    calls[0].provider.try(&.call_id).should eq("call_1")
    calls[0].provider.try(&.item_id).should eq("fc_1")
  end

  it "leaves a probed call open until more input arrives" do
    items = pending_items
    turn = Crig::Operation::Turn.new("openai")

    turn.call_fragment(0, pending_fragment(id: "call_1", name: "add", arguments: %({"a":)))
    turn.close_pending(items, 0, Crig::Operation::IfMalformed::KeepOpen)
    turn.pending_calls.should eq([0])
    turn.pending_id(0).should eq("call_1")

    turn.call_fragment(0, pending_fragment(arguments: "1}"))
    turn.close_pending(items, 0)
    turn.pending_calls.should be_empty
    pending_absorb(turn, items)

    calls = pending_calls(pending_finish(turn))
    calls.size.should eq(1)
    calls[0].function.arguments.should eq(JSON.parse(%({"a":1})))
  end

  it "leaves no pending entry behind when a call fails to close" do
    items = pending_items
    turn = Crig::Operation::Turn.new("openai")

    turn.call_fragment(0, pending_fragment(id: "call_1", name: "add", arguments: %({"a":)))
    expect_raises(Crig::Operation::MalformedToolInput) do
      turn.close_pending(items, 0)
    end
    turn.pending_calls.should be_empty
  end

  it "never publishes a call the decoder drops" do
    items = pending_items
    turn = Crig::Operation::Turn.new("openai")

    turn.call_fragment(0, pending_fragment(id: "call_1", name: "add", arguments: %({"a":1})))
    turn.drop_pending(0)
    turn.pending_calls.should be_empty
    pending_absorb(turn, items)

    pending_calls(pending_finish(turn)).should be_empty
  end

  it "drops every buffered call when the reply ends" do
    items = pending_items
    turn = Crig::Operation::Turn.new("openai")
    text = turn.open_text
    turn.write_text(items, text, "answer")
    turn.call_fragment(0, pending_fragment(name: "add", arguments: %({"a":1})))

    turn.close(items)
    turn.pending_calls.should be_empty
    pending_absorb(turn, items)

    response = turn.partial(Crig::Operation::Finish.new, pending_reply)
    pending_calls(response).should be_empty
    response.choice.any? { |part| part.kind.text? && part.text.try(&.text) == "answer" }.should be_true
  end
end
