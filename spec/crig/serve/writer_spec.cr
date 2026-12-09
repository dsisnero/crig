require "../../spec_helper"

# The bus's completion writer (upstream `serve/writer.rs`, #2538): a handler
# *produces* a streamed reply part by part instead of relaying a provider's, and
# the consumer pulls what it wrote. `Reply.written` owns the writing side; the
# reply ends when the writer finishes, a writer dropped without `finish` leaves a
# truncated stream, and a consumer that stops pulling ends the writer.
#
# Upstream co-polls a future beside a zero-capacity channel. Crystal has no such
# poll, so the writing side is a fiber over an unbuffered `Channel` — the same
# rendezvous — and "the consumer went away" is stated by a scope: `Reply#consume`
# closes the reply from `ensure`, so return, break and raise all end the writer the
# way upstream's `Drop` does. The GC finalizer is only the last resort.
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
  property origins = [] of Crig::Completion::Origin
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

  def origin(origin : Crig::Completion::Origin) : Nil
    @seen.origins << origin
  end

  def discard(layer : String) : Nil
  end

  def patch(kind : WriterKind) : Nil
  end
end

private def writer_observed(reply : WriterReply, seen : WriterSeen) : WriterReply
  reply.observed(true, Crig::Serve::Observed.new(WriterObserver.new(seen)), nil)
end

private def writer_origin : Crig::Completion::Origin
  Crig::Completion::Origin.new("test.api", "test", "model")
end

private def writer_json(source : String) : JSON::Any
  JSON.parse(source)
end

describe "a written reply" do
  # upstream `a_written_reply_names_its_origin_before_its_first_item`: a reply
  # written part by part states who it is from before its first item, so a
  # consumer that stops early still knows.
  it "names its origin before its first item" do
    origin = Crig::Completion::Origin.new("example.api", "example", "example-1")
    reply = WriterReply.written(origin) { |writer| writer.text("prefix") }

    stream = reply.into_stream
    sent = stream.next.as(WriterRelayed)
    sent.kind.origin?.should be_true
    sent.origin.not_nil!.should eq(origin)

    item = stream.next.as(WriterRelayed)
    item.kind.item?.should be_true
  end

  it "reports the request id and document of the reply it relays" do
    finished = ->(request_id : String) do
      reply = WriterReply.written(writer_origin) do |writer|
        writer.request_id(request_id)
        writer.raw(writer_json(%({"id":"body"})))
        writer.finish(Crig::Operation::Finish.new)
      end
      items = reply.into_stream.to_a
      last = items.last
      last.kind.done?.should be_true
      last.response.not_nil!
    end

    response = finished.call("req-1")
    # The reply states the origin the writer's owner supplied.
    response.provider.should eq("test")
    response.origin.api.as_str.should eq("test.api")
    response.provider_request_id.should eq("req-1")
    response.raw_response.should eq(writer_json(%({"id":"body"})))
    finished.call("").provider_request_id.should be_nil
  end

  it "drops the writer without finishing as truncation" do
    reply = WriterReply.written(writer_origin) do |writer|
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
      WriterReply.written(writer_origin) do |writer|
        writer.text("prefix")
        writer.finish(Crig::Operation::Finish.new)
        finished = true
      end,
      seen,
    )

    # The consumer stops pulling early and its scope ends: upstream drops the
    # receiver, which ends the writing future. `ensure` is what makes that
    # deterministic in Crystal.
    reply.consume do |stream|
      # The origin precedes the reply's parts.
      first = stream.next
      first.as(WriterRelayed).kind.origin?.should be_true
      second = stream.next
      second.is_a?(Iterator::Stop).should be_false
      finished.should be_false
      seen.outcomes.should be_empty
    end

    seen.events.should eq(1) # only the pulled prefix was observed
    seen.outcomes.size.should eq(1)
    seen.outcomes.first.as(Crig::ErrorReport).kind.should eq(Crig::ErrorKind::Cancelled)
    finished.should be_false
  end

  it "closes the reply when the consuming scope raises" do
    seen = WriterSeen.new
    finished = false
    reply = writer_observed(
      WriterReply.written(writer_origin) do |writer|
        writer.text("prefix")
        writer.finish(Crig::Operation::Finish.new)
        finished = true
      end,
      seen,
    )

    expect_raises(Exception, "the consumer gave up") do
      reply.consume do |stream|
        stream.next.is_a?(Iterator::Stop).should be_false
        raise Exception.new("the consumer gave up")
      end
    end

    # The raise left the scope, so `ensure` closed it: one cancellation, and the
    # writer never reached its final.
    seen.outcomes.size.should eq(1)
    seen.outcomes.first.as(Crig::ErrorReport).kind.should eq(Crig::ErrorKind::Cancelled)
    finished.should be_false
  end

  it "leaves an answered reply alone when its scope ends" do
    seen = WriterSeen.new
    reply = writer_observed(
      WriterReply.written(writer_origin) do |writer|
        writer.text("done")
        writer.finish(Crig::Operation::Finish.new)
      end,
      seen,
    )

    reply.consume { |stream| stream.each { |_item| } }

    # The fold already resolved the record: closing it adds no cancellation.
    seen.outcomes.size.should eq(1)
    seen.outcomes.first.should be_a(Crig::Effect::Outcome)
  end

  it "keeps the writing side alive after its final until it finishes" do
    release = Channel(Nil).new
    completed = false
    reply = WriterReply.written(writer_origin) do |writer|
      writer.finish(Crig::Operation::Finish.new)
      release.receive
      completed = true
    end

    stream = reply.into_stream
    stream.next.as(WriterRelayed).kind.origin?.should be_true
    stream.next.as(WriterRelayed).kind.done?.should be_true
    completed.should be_false

    release.send(nil)
    stream.next.should be_a(Iterator::Stop)
    completed.should be_true
  end

  it "folds the parts a writer emits into the reply it finishes" do
    reply = WriterReply.written(writer_origin) do |writer|
      writer.text("he")
      writer.text("llo")
      writer.reasoning("why")
      writer.tool_call("add", writer_json(%({"a":1})))
      writer.finish(Crig::Operation::Finish.new)
    end

    items = reply.into_stream.to_a
    items.size.should be > 1
    # The origin is the stream's first item; the parts and the end follow.
    items.first.kind.origin?.should be_true
    items.first.origin.not_nil!.provider.should eq("test")
    response = items.last.response.not_nil!
    response.provider.should eq("test")
    choice = response.choice
    choice.size.should eq(3)
    choice[0].text.not_nil!.text.should eq("hello")
    choice[1].kind.reasoning?.should be_true
    choice[1].reasoning.not_nil!.text.should eq("why")
    call = choice[2].tool_call.not_nil!
    call.function.name.should eq("add")
    call.function.arguments.should eq(writer_json(%({"a":1})))
    call.id.wire.should_not be_empty
  end

  it "carries an in-band error as the last item the consumer takes" do
    reply = WriterReply.written(writer_origin) do |writer|
      writer.text("before")
      writer.error(Crig::ProviderError.response("a tool call needs a name").report)
    end

    stream = reply.into_stream
    pulled = [] of WriterRelayed
    error = expect_raises(Crig::ProviderError) do
      loop { pulled << stream.next.as(WriterRelayed) }
    end
    pulled.should_not be_empty
    pulled.first.kind.origin?.should be_true
    pulled.skip(1).each { |item| item.kind.item?.should be_true }
    error.report.message.should contain("a tool call needs a name")
  end
end
