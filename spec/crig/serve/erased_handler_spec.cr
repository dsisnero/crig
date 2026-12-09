require "../../spec_helper"

# A handler's interface and its erasure (upstream `serve::Serve`, `Handler` and
# `ErasedHandler`, #2538): what a host implements, what an adapter wraps, and the
# box a dispatcher holds. There are no futures in the port, so `serve` answers with
# a `Reply` directly; there is no `Arc<dyn Handler>` either, so erasure is an
# abstract handler box with one adapter per handler type, as `Driver::DynModel`
# does for models.
private alias ServeBoxed = Crig::Serve::ErasedHandler
private alias ServeReplyValue = Crig::Serve::Reply
private alias ServeContext = Crig::Serve::Dispatch
private alias ServeId = Crig::Effect::EffectId
private alias ServeEffect = Crig::Effect::EffectKind
private alias ServeAnswerValue = Crig::Effect::Outcome | Crig::ErrorReport
private alias ServeCompletion = Crig::Completion::CompletionResponse(JSON::Any)
private alias ServeEvent = Crig::Streaming::Relayed

private def serve_descriptor(key : String = "test") : Crig::Effect::HandlerDescriptor
  Crig::Effect::HandlerDescriptor.new(
    Crig::Effect::HandlerKey.from(key),
    Crig::Effect::FamilyDescriptor.custom("test"),
  )
end

private def serve_effect : ServeEffect
  ServeEffect.custom("test", JSON.parse(%(null)))
end

private def serve_response(text : String) : ServeCompletion
  ServeCompletion.new(
    [Crig::Completion::AssistantContent.text(text)],
    Crig::Completion::Usage.new,
    JSON.parse(%({})),
    provider: "test",
  )
end

private def serve_answer(text : String) : ServeAnswerValue
  Crig::Effect::Outcome.completion(serve_response(text))
end

private def serve_terminal(text : String) : ServeEvent
  ServeEvent.done(serve_response(text))
end

private def serve_text(text : String) : ServeEvent
  ServeEvent.item(
    Crig::Streaming::Item(Crig::Streaming::StreamEvent).event(
      Crig::Streaming::StreamEvent.text(Crig::Streaming::Part.of(0), text),
    ),
  )
end

# A reply stream as a consumer reads it: each step is an item, or the failure
# that ends the stream. The port's relays raise an in-band failure, so a failing
# step raises when it is pulled rather than being stored.
private class ServeScriptedStream
  include Iterator(ServeEvent)

  def initialize(@steps : Array(ServeEvent | Crig::ProviderError))
    @index = 0
  end

  def next : ServeEvent | Iterator::Stop
    step = @steps[@index]?
    return Iterator::Stop::INSTANCE if step.nil?

    @index += 1
    case step
    when Crig::ProviderError then raise step
    else                          step
    end
  end
end

private def serve_failure(text : String) : Crig::ProviderError
  Crig::ProviderError.provider(text)
end

# A scripted stream from the steps the spec names, in order.
private def serve_script(*steps : ServeEvent | Crig::ProviderError) : ServeScriptedStream
  scripted = [] of ServeEvent | Crig::ProviderError
  steps.each { |step| scripted << step }
  ServeScriptedStream.new(scripted)
end

# A handler that answers with whatever the spec gave it.
private class ServeAnsweringHandler < Crig::Serve::Serve
  def initialize(@reply : ServeReplyValue, @key : String = "test")
  end

  def descriptor : Crig::Effect::HandlerDescriptor
    serve_descriptor(@key)
  end

  def serve(kind : ServeEffect, dispatch : ServeContext) : ServeReplyValue
    @reply
  end
end

# What an observer saw during one dispatch.
private class ServeHandlerSeen
  property outcomes = [] of ServeAnswerValue
  property events = 0
  property observations = [] of {ServeEvent | Crig::ErrorReport, ServeAnswerValue?}
  property? keep_events = false
end

private class ServeHandlerObserver < Crig::Serve::Observe
  getter seen : ServeHandlerSeen

  def initialize(@seen = ServeHandlerSeen.new)
  end

  def outcome(outcome : ServeAnswerValue) : Nil
    @seen.outcomes << outcome
  end

  def keep_events? : Bool
    @seen.keep_events?
  end

  def event(item : Crig::Streaming::Item(Crig::Streaming::StreamEvent)) : Nil
    @seen.events += 1
  end

  def origin(origin : Crig::Completion::Origin) : Nil
  end

  def discard(layer : String) : Nil
  end

  def patch(kind : ServeEffect) : Nil
  end
end

# An observer that insists the item and its answer arrive in one call.
private class ServeAtomicObserver < Crig::Serve::Observe
  def initialize(@seen : ServeHandlerSeen)
  end

  def outcome(outcome : ServeAnswerValue) : Nil
    raise "a terminal item must carry its answer in stream_item"
  end

  def keep_events? : Bool
    true
  end

  def event(item : Crig::Streaming::Item(Crig::Streaming::StreamEvent)) : Nil
    raise "separate event callback"
  end

  def origin(origin : Crig::Completion::Origin) : Nil
    raise "separate origin callback"
  end

  def stream_error(error : Crig::ErrorReport) : Nil
    raise "separate error callback"
  end

  def stream_item(item : ServeEvent | Crig::ErrorReport, outcome : ServeAnswerValue?) : Nil
    @seen.observations << {item, outcome}
  end

  def discard(layer : String) : Nil
  end

  def patch(kind : ServeEffect) : Nil
  end
end

private def serve_text_of(answer : ServeAnswerValue) : String
  response = answer.as(Crig::Effect::Outcome).completion || raise "expected a completion outcome"
  response.choice.compact_map { |part| part.kind.text? ? part.text.try(&.text) : nil }.join
end

# A relayed item as the wire form a comparison can use: the event (or the
# unmodeled payload) it carries, or the response it ends with.
private def serve_relayed_json(event : ServeEvent) : String
  case event.kind
  in .origin?
    (event.origin || raise "an origin carries its identity").to_json
  in .item?
    (event.item || raise "an item carries its payload").to_json
  in .done?
    (event.response || raise "a terminal carries its response").to_json
  end
end

# What a consumer receives from one reply, through the erased handler: the items
# as their wire form when streaming (a failure included), the answer's wire form
# when unary.
private def serve_delivery(reply : ServeReplyValue, streaming : Bool, observer : Crig::Serve::Observe?) : String
  boxed = ServeBoxed.new(ServeAnsweringHandler.new(reply))
  dispatch = ServeContext.new(ServeId.from_raw(1_u64), streaming)
  dispatch = dispatch.with_observer(observer) if observer
  held = boxed.handle(serve_effect, dispatch)

  unless streaming
    return held.into_outcome.to_json
  end

  items = [] of String
  stream = held.into_stream
  begin
    loop do
      item = stream.next
      break if item.is_a?(Iterator::Stop)

      items << serve_relayed_json(item)
    end
  rescue error : Crig::ProviderError
    items << error.report.to_json
  end
  items.join("\n")
end

describe Crig::Serve::ErasedHandler do
  it "forwards the descriptor a handler advertises" do
    boxed = ServeBoxed.new(ServeAnsweringHandler.new(ServeReplyValue.outcome(serve_answer("hi")), "test"))

    boxed.descriptor.key.as_str.should eq("test")
    boxed.descriptor.family.custom_kind.should eq("test")
  end

  # A unary dispatch is answered as it is, and the observer is told the answer
  # once: the first path to the end is the only one that reports.
  it "answers a unary dispatch and tells the observer once" do
    seen = ServeHandlerSeen.new
    boxed = ServeBoxed.new(ServeAnsweringHandler.new(ServeReplyValue.outcome(serve_answer("hi"))))
    dispatch = ServeContext.new(ServeId.from_raw(1_u64), false)
      .with_observer(ServeHandlerObserver.new(seen))

    answer = boxed.handle(serve_effect, dispatch).into_outcome

    serve_text_of(answer).should eq("hi")
    seen.outcomes.size.should eq(1)
    serve_text_of(seen.outcomes.first).should eq("hi")
  end

  it "reports a handler's setup failure to the consumer and the observer" do
    seen = ServeHandlerSeen.new
    report = Crig::ErrorReport.new(Crig::ErrorKind::Provider, "refused")
    boxed = ServeBoxed.new(ServeAnsweringHandler.new(ServeReplyValue.failure(report)))
    dispatch = ServeContext.new(ServeId.from_raw(1_u64), false)
      .with_observer(ServeHandlerObserver.new(seen))

    answer = boxed.handle(serve_effect, dispatch).into_outcome

    answer.as(Crig::ErrorReport).message.should eq("refused")
    seen.outcomes.size.should eq(1)
    seen.outcomes.first.as(Crig::ErrorReport).message.should eq("refused")
  end

  # An erased handler is a handler: erasing again keeps the allocation, and two
  # erasures of the same handler are different allocations.
  it "compares allocations and re-erases without changing the answer" do
    handler = ServeAnsweringHandler.new(ServeReplyValue.outcome(serve_answer("hi")))
    erased = ServeBoxed.new(handler)
    again = ServeBoxed.new(erased)

    erased.ptr_eq(ServeBoxed.new(handler)).should be_false
    erased.ptr_eq(erased).should be_true
    again.ptr_eq(again).should be_true
    again.descriptor.key.as_str.should eq("test")
    again.handle(serve_effect, ServeContext.new(ServeId.from_raw(1_u64), false))
      .into_outcome.as(Crig::Effect::Outcome).completion.try(&.text).should eq("hi")
  end

  # A streaming dispatch is answered with a stream: the reply is converted, its
  # items are the ones the handler published, and a terminal ends it.
  it "answers a streaming dispatch with the handler's stream" do
    seen = ServeHandlerSeen.new
    reply = ServeReplyValue.stream(serve_script(serve_text("hi"), serve_terminal("hi")))
    boxed = ServeBoxed.new(ServeAnsweringHandler.new(reply))
    dispatch = ServeContext.new(ServeId.from_raw(1_u64), true)
      .with_observer(ServeHandlerObserver.new(seen))

    items = boxed.handle(serve_effect, dispatch).into_stream.to_a

    items.size.should eq(2)
    items.last.kind.done?.should be_true
    seen.outcomes.size.should eq(1)
    serve_text_of(seen.outcomes.first).should eq("hi")
  end

  # Whatever shape a handler answers in — a completed response, a setup failure,
  # a stream with an in-band error, one cut short before its terminal, one with a
  # frame after it, one that ends at once — the items a streaming consumer
  # receives and the answer a unary consumer receives are the same with an
  # observer attached and without one, and the observer is told exactly one
  # answer.
  it "never changes what the consumer receives" do
    shapes = {
      "a completed response"   => -> { ServeReplyValue.outcome(serve_answer("done")) },
      "a setup failure"        => -> { ServeReplyValue.failure(Crig::ErrorReport.new(Crig::ErrorKind::Provider, "refused")) },
      "an in-band error"       => -> { ServeReplyValue.stream(serve_script(serve_failure("mid-stream"), serve_text("after"), serve_terminal("after"))) },
      "a stream cut short"     => -> { ServeReplyValue.stream(serve_script(serve_text("prefix"))) },
      "a frame after terminal" => -> { ServeReplyValue.stream(serve_script(serve_text("body"), serve_terminal("body"), serve_text("late"))) },
      "a stream that ends now" => -> { ServeReplyValue.stream(ServeScriptedStream.new([] of ServeEvent | Crig::ProviderError)) },
    }

    shapes.each do |name, shape|
      [true, false].each do |streaming|
        quiet = serve_delivery(shape.call, streaming, nil)
        seen = ServeHandlerSeen.new
        watched = serve_delivery(shape.call, streaming, ServeHandlerObserver.new(seen))

        watched.should eq(quiet), "#{name}, streaming: #{streaming}"
        seen.outcomes.size.should eq(1), "#{name}, streaming: #{streaming}"
      end
    end
  end

  # A terminal item and its answer are one observation: the answer a consumer
  # folds is recorded once, with the item that carried it — the original response
  # for a completed reply, the fold for a stream, the report for a failure.
  it "records a terminal item with the answer it carries, once" do
    # The failure a stream carries is its report: the answer recorded for it is
    # that report, told with the failing pull.
    first_error = serve_failure("first error")
    cases = [
      {ServeReplyValue.outcome(serve_answer("body")), serve_answer("body")},
      {ServeReplyValue.stream(serve_script(serve_terminal("body"), serve_text("late"), serve_failure("late"))),
       serve_answer("body")},
      {ServeReplyValue.stream(serve_script(first_error, serve_terminal("body"), serve_text("late"))),
       first_error.report.as(ServeAnswerValue)},
    ]

    cases.each do |(reply, expected)|
      seen = ServeHandlerSeen.new
      boxed = ServeBoxed.new(ServeAnsweringHandler.new(reply))
      dispatch = ServeContext.new(ServeId.from_raw(1_u64), true)
        .with_observer(ServeAtomicObserver.new(seen))
      held = boxed.handle(serve_effect, dispatch)

      delivered = 0
      raised = false
      begin
        loop do
          item = held.into_stream.next
          break if item.is_a?(Iterator::Stop)

          delivered += 1
        end
      rescue Crig::ProviderError
        raised = true
      end

      # Every item the consumer pulled is one observation, and the failure that
      # ended the stream is one too: upstream delivers it as an item, the port
      # raises it.
      seen.observations.size.should eq(delivered + (raised ? 1 : 0))
      answers = seen.observations.compact_map { |(item, answer)| answer ? {item, answer} : nil }
      answers.size.should eq(1)
      item, answer = answers.first
      # The answer arrived with a terminal item or with the failure.
      terminal = item.is_a?(Crig::ErrorReport) || item.as(ServeEvent).kind.done?
      terminal.should be_true
      answer.to_json.should eq(expected.to_json)
    end
  end

  # An image has no stream block, so an outcome-only replay rebuilds the stream
  # from the response: what the observer records must be the *original* response —
  # message, response and request ids included — not the re-emitted one.
  it "records the original response for an outcome-only replay" do
    {false, true}.each do |keep_events|
      seen = ServeHandlerSeen.new
      seen.keep_events = keep_events
      response = ServeCompletion.new(
        [
          Crig::Completion::AssistantContent.text("generated image"),
          Crig::Completion::AssistantContent.new(
            Crig::Completion::AssistantContent::Kind::Image,
            image: Crig::Completion::Image.base64("aW1hZ2U="),
          ),
        ],
        Crig::Completion::Usage.new,
        JSON.parse(%({})),
        response_id: "response",
        model: "image-model",
        provider_request_id: "request",
        provider: "test",
      )
      boxed = ServeBoxed.new(
        ServeAnsweringHandler.new(ServeReplyValue.outcome(Crig::Effect::Outcome.completion(response))),
      )
      dispatch = ServeContext.new(ServeId.from_raw(1_u64), true)
        .with_observer(ServeHandlerObserver.new(seen))

      delivered = boxed.handle(serve_effect, dispatch).into_stream.to_a

      # The image travels as an unknown-free end event under its own part.
      delivered.compact_map { |item| item.item.try(&.event).try(&.content) }
        .any? { |content| content.kind.image? }.should be_true

      seen.outcomes.size.should eq(1)
      recorded = seen.outcomes.first.as(Crig::Effect::Outcome).completion
      recorded.should_not be_nil
      recorded.try(&.origin).try(&.response_id).should eq("response")
      recorded.try(&.response_id).should eq("response")
      recorded.try(&.model).should eq("image-model")
      recorded.try(&.provider_request_id).should eq("request")
      # Every relay that is an event is recorded, and only those: the stream's
      # origin and its terminal are not events.
      seen.events.should eq(keep_events ? delivered.count { |item| item.kind.item? } : 0)
    end
  end
end
