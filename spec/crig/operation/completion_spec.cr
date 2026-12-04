require "../../spec_helper"

# Characterization of the completion fold from `operation/completion.rs`
# (upstream #2538, #2613): a decoder writes parts through the writer, the
# fold absorbs the events the consumer sees, and the provider's `Finish`
# plus what the driver learned fold into the response. Ported from
# `streaming/tests.rs` and the fold's own contracts.
private def completion_items : Deque(Crig::Streaming::Item(Crig::Streaming::StreamEvent))
  Deque(Crig::Streaming::Item(Crig::Streaming::StreamEvent)).new
end

private def completion_absorb(turn : Crig::Operation::Turn, items : Deque(Crig::Streaming::Item(Crig::Streaming::StreamEvent))) : Nil
  while item = items.shift?
    turn.absorb(item.event.not_nil!)
  end
end

private def completion_reply(
  provider : String = "openai",
  raw : String = %({"id":"resp_1"}),
  request_id : String? = nil,
) : Crig::Wire::Reply
  Crig::Wire::Reply.new(
    provider: provider,
    raw: JSON.parse(raw),
    provider_request_id: request_id,
  )
end

private def completion_text(response : Crig::Completion::CompletionResponse(JSON::Any)) : String
  response.choice.compact_map { |part| part.kind.text? ? part.text.try(&.text) : nil }.join
end

describe Crig::Operation::Turn do
  it "answers the origin it folds under through the writer door" do
    # A decoder asks the writer which wire, provider and model it is folding a
    # reply under (upstream `Out::origin`) before it decides what a stored item
    # means.
    origin = Crig::Completion::Origin.new("completion-spec", "completion-spec", "spec-1")
    writer = Crig::Wire::Out(Crig::Operation::Completion,
                             Crig::Streaming::StreamEvent,
                             Crig::Operation::Finish,
                             Crig::Operation::Turn).new(
      Crig::Wire::Shared(Crig::Operation::Completion,
                         Crig::Streaming::StreamEvent,
                         Crig::Operation::Finish,
                         Crig::Operation::Turn).new(Crig::Operation::Turn.new(origin))
    )

    writer.origin.provider.should eq("completion-spec")
    writer.origin.model.should eq("spec-1")
    writer.origin.api.should eq(origin.api)
  end

  it "folds the parts with the provider's end" do
    items = completion_items
    turn = Crig::Operation::Turn.new("openai")
    turn.run_item(items, Crig::Operation::Block.text, "Hello")
    turn.run_item(items, Crig::Operation::Block.text, " world")
    turn.end_run(items)
    completion_absorb(turn, items)

    response = turn.finish(
      Crig::Operation::Finish.new(
        usage: Crig::Completion::Usage.new(total_tokens: 7_i64),
        reason: Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop),
        response_id: "resp_1",
        model: "gpt-4o",
      ),
      completion_reply(request_id: "req-1"),
    )

    completion_text(response).should eq("Hello world")
    response.usage.total_tokens.should eq(7)
    response.finish_reason.try(&.kind.stop?).should be_true
    response.origin.response_id.should eq("resp_1")
    response.response_id.should eq("resp_1")
    response.model.should eq("gpt-4o")
    response.provider_request_id.should eq("req-1")
    response.provider.should eq("openai")
    response.raw_response["id"].as_s.should eq("resp_1")
  end

  it "orders the choice by the position its parts started" do
    items = completion_items
    turn = Crig::Operation::Turn.new("openai")
    turn.run_item(items, Crig::Operation::Block.text, "before")
    turn.end_run(items)
    turn.write_content(
      items,
      Crig::Completion::AssistantContent.tool_call(
        "call_1", "lookup", JSON.parse(%({"q":1}))),
    )
    turn.run_item(items, Crig::Operation::Block.reasoning, "thinking")
    turn.end_run(items)
    turn.run_item(items, Crig::Operation::Block.text, "after")
    turn.end_run(items)
    completion_absorb(turn, items)

    response = turn.finish(Crig::Operation::Finish.new, completion_reply)

    response.choice.map(&.kind.to_s).should eq(["Text", "ToolCall", "Reasoning", "Text"])
  end

  it "keeps the parts that ended before an error" do
    items = completion_items
    turn = Crig::Operation::Turn.new("openai")
    turn.run_item(items, Crig::Operation::Block.text, "answer")
    turn.end_run(items)
    turn.write_content(
      items,
      Crig::Completion::AssistantContent.tool_call(
        "call_1", "lookup", JSON.parse(%({"q":1}))),
    )
    completion_absorb(turn, items)

    partial = turn.partial(nil, completion_reply)

    partial.choice.size.should eq(2)
    completion_text(partial).should eq("answer")
  end

  it "reports the text taken of a part still open in a partial" do
    items = completion_items
    turn = Crig::Operation::Turn.new("openai")
    turn.run_item(items, Crig::Operation::Block.text, "kept")
    completion_absorb(turn, items)

    turn.partial(nil, completion_reply).choice.size.should eq(1)
    completion_text(turn.partial(nil, completion_reply)).should eq("kept")

    # Nothing ended, so the folded response has no part yet.
    turn.finish(Crig::Operation::Finish.new, completion_reply).choice.should be_empty
  end

  it "folds streamed reasoning as the turn's own canonical reasoning text" do
    items = completion_items
    turn = Crig::Operation::Turn.new("openai")
    turn.run_item(items, Crig::Operation::Block.reasoning, "think")
    turn.run_item(items, Crig::Operation::Block.reasoning, "ing")
    turn.end_run(items)
    completion_absorb(turn, items)

    reasoning = turn.snapshot.first
    reasoning.kind.reasoning?.should be_true
    reasoning.reasoning.not_nil!.text.should eq("thinking")
    reasoning.reasoning.not_nil!.redacted?.should be_false
  end

  it "lets a restated reasoning part supersede the fragments" do
    items = completion_items
    turn = Crig::Operation::Turn.new("anthropic")
    index = turn.run_item(items, Crig::Operation::Block.reasoning, "streamed")
    turn.restate_item(index, "whole")
    turn.close_item(items, index, true)
    completion_absorb(turn, items)

    reasoning = turn.snapshot.first.reasoning.not_nil!
    reasoning.text.should eq("whole")
  end

  it "drops a text part with neither text nor metadata" do
    items = completion_items
    turn = Crig::Operation::Turn.new("openai")
    index = turn.fresh_index
    turn.open_item(items, index, Crig::Operation::Block.text, JSON::Any.new(nil))
    turn.close_item(items, index, false)
    completion_absorb(turn, items)

    turn.snapshot.should be_empty
    items.should be_empty
  end

  it "keeps a malformed call's bytes without failing the reply" do
    # Upstream's indexed writer reads a call's arguments with
    # `ToolFunction::parse`, so malformed ones never fail the reply: the call
    # becomes visible with no parsed arguments and retains its raw text.
    items = completion_items
    turn = Crig::Operation::Turn.new("openai")
    index = turn.fresh_index
    turn.open_item(items, index, Crig::Operation::Block.call(Crig::Completion::CallId.from_wire("call_1"), "lookup"), JSON::Any.new(nil))
    turn.push_item(items, index, "{not json")
    turn.close_item(items, index, true)
    completion_absorb(turn, items)

    call = turn.snapshot.first.tool_call.not_nil!
    call.function.arguments.should eq(JSON.parse("{}"))
    call.function.invalid_arguments.should eq("{not json")
  end

  it "reads the reply id the end states into its origin" do
    turn = Crig::Operation::Turn.new("openai")

    response = turn.finish(
      Crig::Operation::Finish.new(response_id: "resp_end"),
      completion_reply,
    )

    response.origin.response_id.should eq("resp_end")
  end

  it "closes every part still open, in the order it opened" do
    items = completion_items
    turn = Crig::Operation::Turn.new("openai")
    first = turn.fresh_index
    turn.open_item(items, first, Crig::Operation::Block.text, JSON::Any.new(nil))
    turn.push_item(items, first, "one")
    second = turn.fresh_index
    turn.open_item(items, second, Crig::Operation::Block.text, JSON::Any.new(nil))
    turn.push_item(items, second, "two")
    turn.close_open(items)
    completion_absorb(turn, items)

    turn.snapshot.compact_map { |part| part.text.try(&.text) }.should eq(["one", "two"])
  end
end

describe "Crig::Streaming::Streamed for a completion" do
  it "reports the partial response and the reply's request id" do
    transport = WireSpecStreamTransport.new(stream_frames("start", "hello", "bye", "end"), request_id: "req_9")
    stream = Crig::Driver::Model.new(CompletionSpecWire.new, transport).stream(
      Crig::Completion::Request::CompletionRequest.new(
        chat_history: [Crig::Completion::Message.user("hi")],
      )
    )

    stream.next_item.not_nil!.event.try(&.text).should be_nil
    stream.next_item.not_nil!.event.try(&.text).should eq("hello")
    stream.partial.choice.size.should eq(1)

    stream.next_item.not_nil!.event.try(&.text).should eq("bye")
    stream.next_item.not_nil!.event.not_nil!.event.end?.should be_true
    stream.next_item.should be_nil

    response = stream.finish
    completion_text(response).should eq("hellobye")
    response.provider_request_id.should eq("req_9")
    response.usage.total_tokens.should eq(3)
  end
end
