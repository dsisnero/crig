require "../../spec_helper"

# An answer, or an owned stream whose execution belongs to the driver (upstream
# `serve::Reply`, #2538). A reply's stream is read the port's way: the relayed
# items are pulled, and an in-band failure is raised by the pull rather than
# stored as an item, so the fold turns whatever the stream raised into the report
# a caller reads.
private alias ServeReply = Crig::Serve::Reply
private alias ServeStreamTap = Crig::Serve::StreamTap
private alias ServeFolded = Crig::Serve::Folded
private alias EffectOutcome = Crig::Effect::Outcome
private alias ServeRelayed = Crig::Streaming::Relayed
private alias ServeStreamItem = Crig::Streaming::Item(Crig::Streaming::StreamEvent)

private def serve_reply_response(text : String) : Crig::Completion::CompletionResponse(JSON::Any)
  Crig::Completion::CompletionResponse(JSON::Any).new(
    [Crig::Completion::AssistantContent.text(text)],
    Crig::Completion::Usage.new,
    JSON.parse(%({})),
    provider: "mock",
  )
end

# The response an origin folded, as a relayed terminal.
private def serve_reply_done(text : String) : ServeRelayed
  ServeRelayed.done(serve_reply_response(text))
end

# One text fragment of the reply's first part.
private def serve_reply_text(text : String) : ServeRelayed
  ServeRelayed.item(
    Crig::Streaming::Item(Crig::Streaming::StreamEvent).event(
      Crig::Streaming::StreamEvent.text(Crig::Streaming::Part.of(0), text),
    ),
  )
end

# The text a completion outcome's response carries.
private def serve_reply_text_of(answer : EffectOutcome) : String
  response = answer.completion || raise "expected a completion outcome"

  response.choice.compact_map { |part| part.kind.text? ? part.text.try(&.text) : nil }.join
end

# A completion stream whose frames are the spec's own, so a reply can be folded
# from a real relay instead of a stand-in list.
private def serve_reply_origin(*frames : String)
  transport = WireSpecStreamTransport.new(stream_frames(*frames))
  Crig::Driver::Model.new(CompletionSpecWire.new, transport).stream(
    Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("hi")],
    )
  )
end

# A stream the spec can recognize by its type, so a reply that hands it on can be
# told from one that re-wrapped it.
# The handler's own stream: two items it can be asked about by identity, and a
# close a consumer's `Reply#close` has to reach.
private class ServeReplyMarkerStream
  include Iterator(ServeRelayed)

  getter items : Array(ServeRelayed)
  property? closed

  def initialize(texts : Array(String) = [] of String)
    @items = texts.map do |text|
      ServeRelayed.item(
        ServeStreamItem.event(Crig::Streaming::StreamEvent.text(Crig::Streaming::Part.of(0), text)),
      )
    end
    @index = 0
    @closed = false
  end

  def next : ServeRelayed | Iterator::Stop
    return Iterator::Stop::INSTANCE if @index >= @items.size

    item = @items[@index]
    @index += 1
    item
  end

  def close : Nil
    @closed = true
  end
end

describe Crig::Serve::Reply do
  it "answers a unary consumer with the outcome it was given" do
    reply = ServeReply.outcome(EffectOutcome.completion(serve_reply_response("done")))

    reply.stream?.should be_false
    answer = reply.into_outcome
    answer.should be_a(EffectOutcome)
    serve_reply_text_of(answer.as(EffectOutcome)).should eq("done")
  end

  it "answers a setup failure with the report it was given" do
    reply = ServeReply.failure(Crig::ErrorReport.new(Crig::ErrorKind::Provider, "refused"))

    reply.stream?.should be_false
    answer = reply.into_outcome
    answer.should be_a(Crig::ErrorReport)
    report = answer.as(Crig::ErrorReport)
    report.kind.should eq(Crig::ErrorKind::Provider)
    report.message.should eq("refused")
  end

  it "folds an owned stream to the outcome its origin folded" do
    reply = ServeReply.stream(serve_reply_origin("start", "hi", "end").into_relay)

    reply.stream?.should be_true
    answer = reply.into_outcome
    answer.should be_a(EffectOutcome)
    serve_reply_text_of(answer.as(EffectOutcome)).should eq("hi")
  end

  it "reports a stream that ends without an outcome as truncated" do
    # The origin's transport ran out before its terminal record: the relay closes
    # without a response, which the fold reports as truncation — not as an empty
    # answer.
    answer = ServeReply.stream(serve_reply_origin("start", "cut").into_relay).into_outcome

    answer.should be_a(Crig::ErrorReport)
    report = answer.as(Crig::ErrorReport)
    report.kind.should eq(Crig::ErrorKind::Response)
    report.retryable?.should be_true
    report.message.should eq("ResponseError: the reply ended before the provider ended it")
    report.message.should eq(Crig::Serve.stream_truncated.message)
  end

  it "reports an in-band failure as the failure it relayed" do
    answer = ServeReply.stream(serve_reply_origin("start", "fail").into_relay).into_outcome

    answer.should be_a(Crig::ErrorReport)
    report = answer.as(Crig::ErrorReport)
    report.kind.should eq(Crig::ErrorKind::Provider)
    report.message.should eq("ProviderError: provider down")
    report.retryable?.should be_false
  end

  # A failure that carries no report — a decode stand-in, say — still crosses
  # the fold as a report rather than escaping it: upstream cannot reach this (its
  # items are reports already), so the classification is the `internal` one a
  # boundary ending states for an unknown failure.
  it "reports a failure with no report as an internal one" do
    answer = ServeReply.stream(serve_reply_origin("start", "boom").into_relay).into_outcome

    answer.should be_a(Crig::ErrorReport)
    report = answer.as(Crig::ErrorReport)
    report.kind.should eq(Crig::ErrorKind::Internal)
    report.message.should eq("provider down")
    report.retryable?.should be_false
  end

  # The report a cut-short reply answers with is the provider-truncation failure,
  # which is the one failure worth another attempt.
  it "names truncation as the retryable failure a cut-short reply has" do
    report = Crig::Serve.stream_truncated

    report.kind.should eq(Crig::ErrorKind::Response)
    report.retryable?.should be_true
    report.message.should eq("ResponseError: the reply ended before the provider ended it")
  end

  describe "converting a reply into a stream" do
    # Upstream hands a handler's stream on unchanged. The port wraps it in
    # `Crig::Streaming::RelayStream` — a language-forced divergence: a virtual
    # `Iterator(Relayed)#next` called from inside one of its own implementers
    # crashes Crystal 1.22.3's codegen (`BUG: ... has no type`,
    # `plans/parity/reference/porting-gotchas.md`). Everything a consumer can
    # observe has to survive the wrapper: the handler's own items by identity and
    # order, its end, and its `close`.
    it "hands a stream arm on unchanged, item by item" do
      source = ServeReplyMarkerStream.new(["start", "hi"])
      reply = ServeReply.stream(source)

      stream = reply.into_stream
      stream.next.should be(source.items[0])
      stream.next.should be(source.items[1])
      stream.next.should be_a(Iterator::Stop)

      reply.close
      source.closed?.should be_true
    end

    it "re-emits an answer as its origin, its events, and its response" do
      response = serve_reply_response("hi")
      items = ServeReply.outcome(EffectOutcome.completion(response)).into_stream.to_a

      # Who the reply is from, the three events a text part publishes, then the
      # response the origin folded — the reply a unary consumer got, replayed as
      # the stream it came from.
      items.size.should eq(5)
      items.first.kind.origin?.should be_true
      items.first.origin.not_nil!.should eq(response.origin)
      items[1...4].each { |item| item.kind.item?.should be_true }
      items.last.kind.done?.should be_true
      # The response the consumer folds is the reply the unary consumer got.
      items.last.response.try(&.to_json).should eq(response.to_json)
    end

    # A failure is one item, and the port's relays raise it: a consumer reading
    # the reply's stream sees the report it was answered with.
    it "answers a setup failure with one failing item" do
      report = Crig::ErrorReport.new(Crig::ErrorKind::Provider, "refused")
      stream = ServeReply.failure(report).into_stream

      error = expect_raises(Crig::ProviderError) { stream.next }
      error.report.message.should eq("refused")
      # The failure is the whole stream: nothing follows it.
      stream.next.should be_a(Iterator::Stop)
    end

    # An answer that is not a completion has no events to replay, so it is a
    # streaming dispatch answered wrongly — upstream's `wrong_stream_answer`.
    it "answers another family's outcome with the wrong-stream-answer failure" do
      stream = ServeReply.outcome(EffectOutcome.custom(JSON.parse(%({"ok":true})))).into_stream

      report = expect_raises(Crig::ProviderError) { stream.next }.report
      report.kind.should eq(Crig::ErrorKind::Internal)
      report.message.should eq("a streaming dispatch was answered with a custom outcome")
    end

    # A completed reply's events carry the tool calls the response holds, local
    # ids included: a local call has no provider provenance, and re-emission must
    # not invent one (upstream
    # `response_reemission_preserves_local_tool_ids_without_provider_provenance`).
    it "keeps local tool call ids through re-emission" do
      local = (0..2).map do |index|
        Crig::Completion::AssistantContent.new(
          Crig::Completion::AssistantContent::Kind::ToolCall,
          tool_call: Crig::Completion::ToolCall.from_wire(
            "",
            Crig::Completion::ToolFunction.new("local", JSON.parse(%({"id":#{index}}))),
          ),
        )
      end
      provider_call = Crig::Completion::ToolCall.from_wire(
        "wire-call",
        Crig::Completion::ToolFunction.new("provider", JSON.parse(%({"x":1}))),
      )
      calls = local + [
        Crig::Completion::AssistantContent.new(
          Crig::Completion::AssistantContent::Kind::ToolCall,
          tool_call: provider_call,
        ),
      ]
      response = Crig::Completion::CompletionResponse(JSON::Any).new(
        calls,
        Crig::Completion::Usage.new,
        JSON.parse(%({})),
        provider: "mock",
      )

      items = ServeReply.outcome(EffectOutcome.completion(response)).into_stream.to_a
      published = items.compact_map do |item|
        content = item.item.try(&.event).try(&.content)
        content if content.try(&.kind.tool_call?)
      end

      # Every call is published with the identity it was built with...
      published.map(&.to_json).should eq(calls.map(&.to_json))
      # ...and the response that ends the stream keeps the same choice.
      items.last.response.try(&.choice.map(&.to_json)).should eq(calls.map(&.to_json))
    end
  end

  describe Crig::Serve::StreamTap do
    it "yields only the first outcome it sees" do
      tap = ServeStreamTap.new
      tap.observe(serve_reply_text("prefix")).should be_nil

      first = tap.observe(serve_reply_done("first"))
      first.should_not be_nil
      serve_reply_text_of(first.as(EffectOutcome)).should eq("first")

      # A later terminal and a later item yield nothing more.
      tap.observe(serve_reply_done("second")).should be_nil
      tap.observe(serve_reply_text("late")).should be_nil
    end
  end

  describe Crig::Serve::Folded do
    it "reads the outcome a layer's tap already folded" do
      folded = ServeFolded.new
      folded.write(EffectOutcome.completion(serve_reply_response("layer")))
      events = [serve_reply_text("hint"), serve_reply_done("stream")].each

      answer = ServeReply.stream(events).into_outcome(folded)

      serve_reply_text_of(answer.as(EffectOutcome)).should eq("layer")
      # The slot is taken, not read: the fold that consumed it leaves it empty.
      folded.take.should be_nil
    end

    # A layer's tap is the only fold then: it must write the slot, so a stream
    # whose tap wrote nothing is cut short even though its terminal arrived.
    it "reports truncation when a layer's tap never wrote the fold" do
      events = [serve_reply_text("hint"), serve_reply_done("stream")].each

      answer = ServeReply.stream(events).into_outcome(ServeFolded.new)

      answer.should be_a(Crig::ErrorReport)
      answer.as(Crig::ErrorReport).message
        .should eq("ResponseError: the reply ended before the provider ended it")
    end
  end
end
