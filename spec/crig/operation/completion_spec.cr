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
  it "folds the parts with the provider's end" do
    items = completion_items
    turn = Crig::Operation::Turn.new("openai")
    slot = turn.open_text
    turn.write_text(items, slot, "Hello")
    turn.write_text(items, slot, " world")
    turn.end_text(items, slot)
    completion_absorb(turn, items)

    response = turn.finish(
      Crig::Operation::Finish.new(
        usage: Crig::Completion::Usage.new(total_tokens: 7_i64),
        reason: Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop),
        message_id: "msg_1",
        response_id: "resp_1",
        model: "gpt-4o",
      ),
      completion_reply(request_id: "req-1"),
    )

    completion_text(response).should eq("Hello world")
    response.usage.total_tokens.should eq(7)
    response.finish_reason.try(&.kind.stop?).should be_true
    response.message_id.should eq("msg_1")
    response.response_id.should eq("resp_1")
    response.model.should eq("gpt-4o")
    response.provider_request_id.should eq("req-1")
    response.provider.should eq("openai")
    response.raw_response["id"].as_s.should eq("resp_1")
  end

  it "orders the choice by the position its parts started" do
    items = completion_items
    turn = Crig::Operation::Turn.new("openai")
    before = turn.open_text
    turn.write_text(items, before, "before")
    turn.end_text(items, before)
    turn.write_call(items, Crig::Completion::ToolCall.new("call_1", Crig::Completion::ToolFunction.new("lookup", JSON.parse(%({"q":1})))))
    reasoning = turn.open_reasoning
    turn.write_reasoning(items, reasoning, "thinking")
    turn.end_reasoning(items, reasoning)
    after = turn.open_text
    turn.write_text(items, after, "after")
    turn.end_text(items, after)
    completion_absorb(turn, items)

    response = turn.finish(Crig::Operation::Finish.new, completion_reply)

    response.choice.map(&.kind.to_s).should eq(["Text", "ToolCall", "Reasoning", "Text"])
  end

  it "keeps the parts that ended before an error" do
    items = completion_items
    turn = Crig::Operation::Turn.new("openai")
    slot = turn.open_text
    turn.write_text(items, slot, "answer")
    turn.end_text(items, slot)
    turn.write_call(items, Crig::Completion::ToolCall.new("call_1", Crig::Completion::ToolFunction.new("lookup", JSON.parse(%({"q":1})))))
    completion_absorb(turn, items)

    partial = turn.partial(nil, completion_reply)

    partial.choice.size.should eq(2)
    completion_text(partial).should eq("answer")
  end

  it "reports the text taken of a part still open in a partial" do
    items = completion_items
    turn = Crig::Operation::Turn.new("openai")
    slot = turn.open_text
    turn.write_text(items, slot, "kept")
    completion_absorb(turn, items)

    turn.partial(nil, completion_reply).choice.size.should eq(1)
    completion_text(turn.partial(nil, completion_reply)).should eq("kept")

    # Nothing ended, so the folded response has no part yet.
    turn.finish(Crig::Operation::Finish.new, completion_reply).choice.should be_empty
  end

  it "seals the reasoning it folds to the reply's provider, or to the issuer the decoder named" do
    items = completion_items
    turn = Crig::Operation::Turn.new("openai")
    slot = turn.open_reasoning
    turn.write_reasoning(items, slot, "thinking")
    turn.end_reasoning(items, slot)
    completion_absorb(turn, items)

    turn.reasoning_issuer.name.should eq("openai")
    reasoning = turn.snapshot.first
    reasoning.reasoning_issuer.not_nil!.name.should eq("openai")

    relayed = Crig::Operation::Turn.new("openrouter")
    relayed.issued_by(Crig::Completion::Issuer.new("anthropic"))
    relayed_items = completion_items
    slot = relayed.open_reasoning
    relayed.write_reasoning(relayed_items, slot, "thinking")
    relayed.end_reasoning(relayed_items, slot)
    completion_absorb(relayed, relayed_items)
    partial = relayed.partial(nil, completion_reply(provider: "openrouter"))

    partial.choice.first.reasoning_issuer.not_nil!.name.should eq("anthropic")
  end

  it "lets a restated reasoning part supersede the fragments" do
    items = completion_items
    turn = Crig::Operation::Turn.new("anthropic")
    slot = turn.open_reasoning
    turn.write_reasoning(items, slot, "streamed")
    restated = Crig::Completion::Reasoning.new_with_signature("whole", "sig")
    turn.end_reasoning(items, slot, Crig::Operation::Seal.new(id: "rs_1", restated: restated))
    completion_absorb(turn, items)

    reasoning = turn.snapshot.first.reasoning.not_nil!
    reasoning.id.should eq("rs_1")
    reasoning.display_text.should eq("whole")
    reasoning.first_signature.should eq("sig")
  end

  it "drops a text part with neither text nor metadata" do
    items = completion_items
    turn = Crig::Operation::Turn.new("openai")
    slot = turn.open_text
    turn.end_text(items, slot)
    completion_absorb(turn, items)

    turn.snapshot.should be_empty
    items.should be_empty
  end

  it "fails the reply for a closed call whose arguments do not parse" do
    items = completion_items
    turn = Crig::Operation::Turn.new("openai")
    slot = turn.open_call("call_1", "lookup")
    turn.push_arguments(slot, "{not json")

    expect_raises(Crig::Operation::MalformedToolInput) do
      turn.close_call(items, slot)
    end
  end

  it "delivers an empty object for a superseded malformed call" do
    items = completion_items
    turn = Crig::Operation::Turn.new("openai")
    slot = turn.open_call("call_1", "lookup")
    turn.push_arguments(slot, "{not json")
    turn.close_call(items, slot, Crig::Operation::IfMalformed::EmptyObject)
    completion_absorb(turn, items)

    call = turn.snapshot.first.tool_call.not_nil!
    call.function.arguments.should eq(JSON.parse("{}"))
  end

  it "lets the message id the writer recorded outrank the end's" do
    turn = Crig::Operation::Turn.new("openai")
    turn.record_message_id("msg_recorded")

    response = turn.finish(
      Crig::Operation::Finish.new(message_id: "msg_end"),
      completion_reply,
    )

    response.message_id.should eq("msg_recorded")
  end

  it "closes every part still open, in the order it opened" do
    items = completion_items
    turn = Crig::Operation::Turn.new("openai")
    first = turn.open_text
    turn.write_text(items, first, "one")
    second = turn.open_text
    turn.write_text(items, second, "two")
    turn.close_open(items)
    completion_absorb(turn, items)

    turn.snapshot.compact_map { |part| part.text.try(&.text) }.should eq(["one", "two"])
  end
end

# A completion wire whose frames are commands: `start`, `answer`,
# `thinking`, `end`. It records a message id and a final `Finish`.
private class CompletionSpecOut
  alias Type = Crig::Wire::Out(
    Crig::Operation::Completion,
    Crig::Streaming::StreamEvent,
    Crig::Operation::Finish,
    Crig::Operation::Turn,
  )
end

private class CompletionSpecDecoder < Crig::Wire::Decoder(
  Crig::Operation::Completion,
  Crig::Streaming::StreamEvent,
  Crig::HttpClient::WireFrame,
  CompletionSpecOut::Type,
)
  def initialize
    @slot = nil.as(Int32?)
  end

  def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(Crig::Streaming::StreamEvent)
    event = case frame.as_str
            when "start"
              Crig::Streaming::StreamEvent.start(Crig::Streaming::Part.new(0), Crig::Streaming::PartKind::Text)
            else
              Crig::Streaming::StreamEvent.text(Crig::Streaming::Part.new(0), frame.as_str)
            end
    Crig::Wire::WireEvent(Crig::Streaming::StreamEvent).known(event)
  end

  def decode(event : Crig::Streaming::StreamEvent, writer : CompletionSpecOut::Type) : Crig::Wire::Flow
    writer.issued_by(Crig::Completion::Issuer.new("anthropic"))
    writer.message_id("msg_1")
    case event.event
    in .start?
      @slot = writer.open_text
    in .text?
      text = event.text || return Crig::Wire::Flow::More
      slot = @slot || raise "the reply wrote text before its part started"
      writer.write_text(slot, text)
      if text == "bye"
        writer.end_text(slot)
        writer.end(Crig::Operation::Finish.new(
          usage: Crig::Completion::Usage.new(total_tokens: 3_i64),
          reason: Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop),
        ))
        return Crig::Wire::Flow::Ended
      end
    in .reasoning?, .arguments?, .end?
    end
    Crig::Wire::Flow::More
  end
end

private class CompletionSpecWire
  include Crig::Wire::Wire

  alias Op = Crig::Operation::Completion
  alias Frame = Crig::HttpClient::WireFrame
  alias Payload = Crig::Wire::Encoded

  def describe : Crig::Wire::Descriptor
    Crig::Wire::Descriptor.new("completion-spec").model("spec-1")
  end

  def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
    Crig::Wire::Encoded.new(
      HTTP::Request.new("POST", "https://completion.invalid/v1/chat"),
      Crig::HttpClient::Framing::Sse,
    )
  end

  def decoder : Crig::Wire::Decoder(Op, Crig::Streaming::StreamEvent, Frame, CompletionSpecOut::Type)
    CompletionSpecDecoder.new
  end
end

describe "Crig::Streaming::Streamed for a completion" do
  it "reports the partial response, the recorded message id, and the reasoning issuer" do
    transport = WireSpecStreamTransport.new(stream_frames("start", "hello", "bye"), request_id: "req_9")
    stream = Crig::Driver::Model.new(CompletionSpecWire.new, transport).stream(
      Crig::Completion::Request::CompletionRequest.new(
        chat_history: [Crig::Completion::Message.user("hi")],
      )
    )

    stream.next_item.not_nil!.event.try(&.text).should be_nil
    stream.next_item.not_nil!.event.try(&.text).should eq("hello")
    stream.partial.choice.size.should eq(1)
    stream.message_id.should eq("msg_1")
    stream.reasoning_issuer.name.should eq("anthropic")

    stream.next_item.not_nil!.event.try(&.text).should eq("bye")
    stream.next_item.not_nil!.event.not_nil!.event.end?.should be_true
    stream.next_item.should be_nil

    response = stream.finish
    completion_text(response).should eq("hellobye")
    response.message_id.should eq("msg_1")
    response.provider_request_id.should eq("req_9")
    response.usage.total_tokens.should eq(3)
  end
end
