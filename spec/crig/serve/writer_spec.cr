require "../../spec_helper"

# The bus's completion writer (upstream `serve/writer.rs`, #2538): a handler
# *produces* a streamed reply part by part instead of relaying a provider's, and
# the consumer pulls what it wrote. `Reply.written` owns the writing side; the
# reply ends when the writer finishes, a writer dropped without `finish` leaves a
# truncated stream, and a consumer that stops pulling ends the writer.
#
# Upstream co-polls a future beside a zero-capacity channel. Crystal has no such
# poll, so the writing side is a fiber over an unbuffered `Channel` — the same
# rendezvous — and "the consumer went away" is stated explicitly (`#close`) with
# the GC finalizer as the best-effort equivalent of upstream's `Drop`.
private alias WriterReply = Crig::Serve::Reply
private alias WriterKind = Crig::Effect::EffectKind
private alias WriterDispatch = Crig::Serve::Dispatch
private alias WriterId = Crig::Effect::EffectId
private alias WriterAnswer = Crig::Effect::Outcome | Crig::ErrorReport
private alias WriterRelayed = Crig::Streaming::Relayed
private alias WriterStreamItem = Crig::Streaming::Item(Crig::Streaming::StreamEvent)

# What the spec's observer saw.
private class WriterSeen
  property outcomes = [] of WriterAnswer
  property events = 0
end

private class WriterObserver < Crig::Serve::Observe
  getter seen : WriterSeen

  def initialize(@seen = WriterSeen.new)
  end

  def outcome(outcome : WriterAnswer) : Nil
    @seen.outcomes << outcome
  end

  def keep_events? : Bool
    true
  end

  def event(item : WriterStreamItem) : Nil
    @seen.events += 1
  end

  def discard(layer : String) : Nil
  end

  def patch(kind : WriterKind) : Nil
  end
end

private def writer_observed(reply : WriterReply, seen : WriterSeen) : WriterReply
  reply.observed(true, Crig::Serve::Observed.new(WriterObserver.new(seen)), nil)
end

private def writer_json(source : String) : JSON::Any
  JSON.parse(source)
end

describe "a written reply" do
  it "reports the request id and document of the reply it relays" do
    finished = ->(request_id : String) do
      reply = WriterReply.written do |writer|
        writer.request_id(request_id)
        writer.raw(writer_json(%({"id":"body"})))
        writer.finish("relay", Crig::Operation::Finish.new)
      end
      items = reply.into_stream.to_a
      last = items.last
      last.kind.done?.should be_true
      last.response.not_nil!
    end

    response = finished.call("req-1")
    response.provider.should eq("relay")
    response.provider_request_id.should eq("req-1")
    response.raw_response.should eq(writer_json(%({"id":"body"})))
    finished.call("").provider_request_id.should be_nil
  end

  it "drops the writer without finishing as truncation" do
    reply = WriterReply.written do |writer|
      writer.text("prefix")
    end

    answer = reply.into_outcome
    answer.should be_a(Crig::ErrorReport)
    answer = answer.as(Crig::ErrorReport)
    answer.should eq(Crig::Serve.stream_truncated)
  end

  it "does not record the unpulled final of a backpressured writer" do
    seen = WriterSeen.new
    finished = false
    reply = writer_observed(
      WriterReply.written do |writer|
        writer.text("prefix")
        writer.finish("test", Crig::Operation::Finish.new)
        finished = true
      end,
      seen,
    )

    stream = reply.into_stream
    first = stream.next
    first.is_a?(Iterator::Stop).should be_false
    finished.should be_false
    seen.outcomes.should be_empty

    # The consumer stopped pulling: upstream drops the receiver, which ends the
    # writing future. Crystal states it explicitly.
    reply.close

    seen.events.should eq(1) # only the pulled prefix was observed
    seen.outcomes.size.should eq(1)
    seen.outcomes.first.as(Crig::ErrorReport).kind.should eq(Crig::ErrorKind::Cancelled)
    finished.should be_false
  end

  it "keeps the writing side alive after its final until it finishes" do
    release = Channel(Nil).new
    completed = false
    reply = WriterReply.written do |writer|
      writer.finish("writer", Crig::Operation::Finish.new)
      release.receive
      completed = true
    end

    stream = reply.into_stream
    stream.next.as(WriterRelayed).kind.done?.should be_true
    completed.should be_false

    release.send(nil)
    stream.next.should be_a(Iterator::Stop)
    completed.should be_true
  end

  it "folds the parts a writer emits into the reply it finishes" do
    reply = WriterReply.written do |writer|
      writer.text("he")
      writer.text("llo")
      writer.reasoning("why")
      writer.tool_call("add", writer_json(%({"a":1})))
      writer.finish("written", Crig::Operation::Finish.new)
    end

    items = reply.into_stream.to_a
    items.size.should be > 1
    response = items.last.response.not_nil!
    response.provider.should eq("written")
    choice = response.choice
    choice.size.should eq(3)
    choice[0].text.not_nil!.text.should eq("hello")
    choice[1].kind.reasoning?.should be_true
    choice[1].reasoning.not_nil!.content.first.text.should eq("why")
    call = choice[2].tool_call.not_nil!
    call.function.name.should eq("add")
    call.function.arguments.should eq(writer_json(%({"a":1})))
    call.id.should_not be_empty
  end

  it "carries an in-band error as the last item the consumer takes" do
    reply = WriterReply.written do |writer|
      writer.text("before")
      writer.error(Crig::ProviderError.response("a tool call needs a name").report)
    end

    stream = reply.into_stream
    pulled = [] of WriterRelayed
    error = expect_raises(Crig::ProviderError) do
      loop { pulled << stream.next.as(WriterRelayed) }
    end
    pulled.should_not be_empty
    pulled.each { |item| item.kind.item?.should be_true }
    error.report.message.should contain("a tool call needs a name")
  end
end
