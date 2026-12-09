require "../../spec_helper"

# Host policy before a handler and after its first answer (upstream
# `serve/layer.rs`, #2538): a layer sees every dispatch before the inner handler
# does and every answer after, and may patch the effect (never its family or a
# tool's bound name) or replace the answer (the record keeps the handler's own).
# Recording observes the innermost handler: a denial leaves no record.
private alias LayerPolicy = Crig::Serve::Intercept
private alias LayerDecision = Crig::Serve::Decision
private alias LayerVerdict = Crig::Serve::Verdict
private alias LayerBox = Crig::Serve::ErasedHandler
private alias LayerDispatch = Crig::Serve::Dispatch
private alias LayerId = Crig::Effect::EffectId
private alias LayerKind = Crig::Effect::EffectKind
private alias LayerAnswer = Crig::Effect::Outcome | Crig::ErrorReport
private alias LayerRelayed = Crig::Streaming::Relayed
private alias LayerReplyValue = Crig::Serve::Reply

private def layer_custom(payload : JSON::Any) : LayerKind
  LayerKind.custom("test", payload)
end

private def layer_descriptor(key : String) : Crig::Effect::HandlerDescriptor
  Crig::Effect::HandlerDescriptor.new(
    Crig::Effect::HandlerKey.from(key),
    Crig::Effect::FamilyDescriptor.custom("test"),
  )
end

# Answers a custom effect with its payload, and counts its calls.
private class LayerEcho < Crig::Serve::Serve
  getter served : Int32

  def initialize
    @served = 0
  end

  def descriptor : Crig::Effect::HandlerDescriptor
    layer_descriptor("echo")
  end

  def serve(kind : LayerKind, dispatch : LayerDispatch) : LayerReplyValue
    @served += 1
    payload = kind.payload
    if payload
      LayerReplyValue.outcome(Crig::Effect::Outcome.custom(payload))
    else
      LayerReplyValue.failure(
        Crig::ErrorReport.new(Crig::ErrorKind::Internal, "echo received #{kind.name}"),
      )
    end
  end
end

# A reply stream the spec scripts: each step is an item, or the failure that ends
# the stream (the port's relays raise rather than store one).
private class LayerScriptedStream
  include Iterator(LayerRelayed)

  def initialize(@steps : Array(LayerRelayed | Crig::ProviderError))
    @index = 0
  end

  def next : LayerRelayed | Iterator::Stop
    step = @steps[@index]?
    return Iterator::Stop::INSTANCE if step.nil?

    @index += 1
    case step
    when Crig::ProviderError then raise step
    else                          step
    end
  end
end

# Streams two text fragments and a terminal, then ends.
private class LayerStreamer < Crig::Serve::Serve
  def descriptor : Crig::Effect::HandlerDescriptor
    layer_descriptor("streamer")
  end

  def serve(kind : LayerKind, dispatch : LayerDispatch) : LayerReplyValue
    response = Crig::Completion::CompletionResponse(JSON::Any).new(
      [Crig::Completion::AssistantContent.text("hello")],
      Crig::Completion::Usage.new,
      JSON.parse(%({})),
      provider: "layer-spec",
    )
    steps = [] of LayerRelayed | Crig::ProviderError
    steps << LayerRelayed.item(
      Crig::Streaming::Item(Crig::Streaming::StreamEvent).event(
        Crig::Streaming::StreamEvent.text(Crig::Streaming::Part.of(0), "hel"),
      ),
    )
    steps << LayerRelayed.item(
      Crig::Streaming::Item(Crig::Streaming::StreamEvent).event(
        Crig::Streaming::StreamEvent.text(Crig::Streaming::Part.of(0), "lo"),
      ),
    )
    steps << LayerRelayed.done(response)
    LayerReplyValue.stream(LayerScriptedStream.new(steps))
  end
end

# The spec's policy: records what it saw, and decides as the spec configured.
private class LayerPolicyProbe < Crig::Serve::Intercept
  getter seen : Array(String)

  def initialize(
    @label : String,
    @seen = [] of String,
    @before : Proc(LayerKind, LayerDecision) = ->(_kind : LayerKind) { LayerDecision.proceed },
    @after : Proc(LayerAnswer, LayerVerdict) = ->(_answer : LayerAnswer) : LayerVerdict { LayerVerdict.keep },
  )
  end

  def name : String
    @label
  end

  def before(id : LayerId, kind : LayerKind) : LayerDecision
    @seen << "#{@label}.before"
    @before.call(kind)
  end

  def after(id : LayerId, kind : LayerKind, answer : LayerAnswer) : LayerVerdict
    @seen << "#{@label}.after"
    @after.call(answer)
  end
end

# A recorder's view of one dispatch: the answer, the events, and the two
# verdicts a layer takes on its behalf.
private class LayerTapped < Crig::Serve::Observe
  property outcomes = [] of LayerAnswer
  property events = 0
  property discarded = 0
  property patched = [] of LayerKind

  def outcome(outcome : LayerAnswer) : Nil
    @outcomes << outcome
  end

  def keep_events? : Bool
    true
  end

  def event(item : Crig::Streaming::Item(Crig::Streaming::StreamEvent)) : Nil
    @events += 1
  end

  def origin(origin : Crig::Completion::Origin) : Nil
  end

  def discard(layer : String) : Nil
    @discarded += 1
  end

  def patch(kind : LayerKind) : Nil
    @patched << kind
  end
end

# One unary dispatch through `handler`, with a recording tap: the consumer's
# answer and the tap's view.
private def layer_unary(handler : LayerBox, kind : LayerKind, tap = LayerTapped.new)
  dispatch = LayerDispatch.new(LayerId.from_raw(7_u64), false).with_observer(tap)
  {handler.handle(kind, dispatch).into_outcome, tap}
end

# One streamed dispatch through `handler`: the events a consumer receives before
# the ending, and the error that ended it (nil when it simply ended).
private def layer_streamed(handler : LayerBox, kind : LayerKind, tap = LayerTapped.new)
  dispatch = LayerDispatch.new(LayerId.from_raw(9_u64), true).with_observer(tap)
  events = [] of LayerRelayed
  ending = nil
  stream = handler.handle(kind, dispatch).into_stream
  begin
    loop do
      item = stream.next
      break if item.is_a?(Iterator::Stop)

      events << item.as(LayerRelayed)
    end
  rescue error : Crig::ProviderError
    ending = error.report
  end
  {events, ending, tap}
end

private def layer_payload(answer : LayerAnswer) : JSON::Any?
  answer.as(Crig::Effect::Outcome).custom
end

describe Crig::Serve::Layer do
  it "nests outward from the handler, outermost first" do
    handler = LayerBox.new(LayerEcho.new)
      .layered(LayerPolicyProbe.new("a"))
      .layered(LayerPolicyProbe.new("b"))
    tap = LayerTapped.new
    dispatch = LayerDispatch.new(LayerId.from_raw(7_u64), false).with_observer(tap)
    answer = handler.handle(layer_custom(JSON.parse(%(1))), dispatch).into_outcome

    # The name is the driver's view: the inner's key, the layers outermost first.
    handler.descriptor.key.as_str.should eq("echo")
    handler.descriptor.layers.should eq(["b", "a"])

    layer_payload(answer).should eq(JSON.parse(%(1)))
    # The record is the handler's answer, once, and nothing was decided away.
    tap.outcomes.size.should eq(1)
    tap.discarded.should eq(0)
  end

  it "runs every layer's before inward and every after outward" do
    seen = [] of String
    handler = LayerBox.new(LayerEcho.new)
      .layered(LayerPolicyProbe.new("a", seen))
      .layered(LayerPolicyProbe.new("b", seen))
    layer_unary(handler, layer_custom(JSON.parse(%(1))))

    seen.should eq(["b.before", "a.before", "a.after", "b.after"])
  end
end

describe "a layer's decisions" do
  it "serves the patch a layer of the same family asks for" do
    tap = LayerTapped.new
    patcher = LayerPolicyProbe.new(
      "patcher",
      before: ->(_kind : LayerKind) { LayerDecision.patch(layer_custom(JSON.parse(%("patched")))) },
    )
    handler = LayerBox.new(LayerEcho.new).layered(patcher)

    answer = layer_unary(handler, layer_custom(JSON.parse(%("original"))), tap)

    layer_payload(answer[0]).should eq(JSON.parse(%("patched")))
    # The record holds what was served, and the tap saw the patch.
    tap.outcomes.size.should eq(1)
    layer_payload(tap.outcomes.first).should eq(JSON.parse(%("patched")))
    tap.patched.size.should eq(1)
    tap.patched.first.payload.should eq(JSON.parse(%("patched")))
  end

  it "refuses a patch of another family, before any dispatch" do
    tap = LayerTapped.new
    seen = [] of String
    wrong = LayerPolicyProbe.new(
      "wrong",
      seen,
      ->(_kind : LayerKind) {
        LayerDecision.patch(LayerKind.memory(Crig::Effect::MemoryOp.clear(Crig::ConversationId.from("c"))))
      },
    )
    echo = LayerEcho.new
    handler = LayerBox.new(echo).layered(wrong)

    answer, _tap = layer_unary(handler, layer_custom(JSON.parse(%(1))), tap)

    report = answer.as(Crig::ErrorReport)
    report.kind.should eq(Crig::ErrorKind::Internal)
    report.retryable?.should be_false
    report.message.includes?("layer `wrong`").should be_true
    report.message.includes?("custom").should be_true
    report.message.includes?("memory").should be_true
    echo.served.should eq(0)
    tap.outcomes.should be_empty
    tap.discarded.should eq(1)
    seen.should eq(["wrong.before"])
  end

  it "refuses a patch that retargets a tool, before any dispatch" do
    tap = LayerTapped.new
    seen = [] of String
    retarget = LayerPolicyProbe.new(
      "outer",
      seen,
      ->(_kind : LayerKind) { LayerDecision.patch(LayerKind.tool_call("allowed", "{}")) },
    )
    echo = LayerEcho.new
    handler = LayerBox.new(echo).layered(retarget)

    answer, _tap = layer_unary(handler, LayerKind.tool_call("original", "{}"), tap)

    report = answer.as(Crig::ErrorReport)
    report.kind.should eq(Crig::ErrorKind::Internal)
    report.message.includes?("layer `outer`").should be_true
    report.message.includes?("`original`").should be_true
    report.message.includes?("`allowed`").should be_true
    # Never execute the original under an authorized replacement name.
    echo.served.should eq(0)
    tap.patched.should be_empty
    tap.discarded.should eq(1)
    seen.should eq(["outer.before"])
  end

  it "denies a dispatch without reaching the handler or the record" do
    tap = LayerTapped.new
    gate = LayerPolicyProbe.new("gate", before: ->(_kind : LayerKind) { LayerDecision.deny("not today") })
    echo = LayerEcho.new
    handler = LayerBox.new(echo).layered(gate)

    answer, _tap = layer_unary(handler, layer_custom(JSON.parse(%(1))), tap)

    report = answer.as(Crig::ErrorReport)
    report.kind.should eq(Crig::ErrorKind::Denied)
    report.retryable?.should be_false
    report.message.should eq("not today")
    echo.served.should eq(0)
    tap.outcomes.should be_empty
    tap.discarded.should eq(1)
  end

  # A denial with a kind of its own meaning travels as given.
  it "travels a denial's own kind as given" do
    stop = LayerPolicyProbe.new(
      "stop",
      before: ->(_kind : LayerKind) {
        LayerDecision.deny(Crig::ErrorReport.new(Crig::ErrorKind::Cancelled, "the program stops"))
      },
    )
    handler = LayerBox.new(LayerEcho.new).layered(stop)

    answer, _tap = layer_unary(handler, layer_custom(JSON.parse(%(1))))

    answer.as(Crig::ErrorReport).kind.should eq(Crig::ErrorKind::Cancelled)
  end
end

describe "a layer's verdicts" do
  it "keeps the handler's answer in the record when it replaces one" do
    tap = LayerTapped.new
    dispatch = LayerDispatch.new(LayerId.from_raw(7_u64), false).with_observer(tap)
    replacer = LayerPolicyProbe.new(
      "replacer",
      after: ->(_answer : LayerAnswer) : LayerVerdict {
        LayerVerdict.replace(Crig::Effect::Outcome.custom(JSON.parse(%("replaced"))))
      },
    )
    handler = LayerBox.new(LayerEcho.new).layered(replacer)

    answer = handler.handle(layer_custom(JSON.parse(%("real"))), dispatch).into_outcome

    # The consumer receives the replacement...
    layer_payload(answer).should eq(JSON.parse(%("replaced")))
    # ...while the record holds the handler's own answer, and the verdict is
    # attributed to the layer that took it.
    tap.outcomes.size.should eq(1)
    layer_payload(tap.outcomes.first).should eq(JSON.parse(%("real")))
    dispatch.replaced_by.should eq("replacer")
  end

  it "sees the folded answer in after, over a streaming handler" do
    tapped = LayerTapped.new
    folded = nil.as(LayerAnswer?)
    watcher = LayerPolicyProbe.new(
      "fold",
      after: ->(answer : LayerAnswer) : LayerVerdict {
        folded = answer
        LayerVerdict.keep
      },
    )
    handler = LayerBox.new(LayerStreamer.new).layered(watcher)

    events, ending, tap = layer_streamed(handler, layer_custom(JSON.parse(%(1))), tapped)

    ending.should be_nil
    events.size.should eq(3)
    events.last.kind.done?.should be_true
    # `after` saw the fold the record stores: the completion the events fold into.
    folded.should_not be_nil
    text = folded.as(LayerAnswer).as(Crig::Effect::Outcome).completion
      .try(&.choice.compact_map { |part| part.kind.text? ? part.text.try(&.text) : nil }.join)
    text.should eq("hello")
    tap.outcomes.size.should eq(1)
    # The events the consumer read are the events the record kept.
    tap.events.should eq(events.size - 1)
  end

  it "follows a streamed answer with the error a layer replaces it with" do
    cut = LayerPolicyProbe.new(
      "cut",
      after: ->(_answer : LayerAnswer) : LayerVerdict {
        LayerVerdict.replace(Crig::ErrorReport.new(Crig::ErrorKind::Cancelled, "the program stops"))
      },
    )
    handler = LayerBox.new(LayerStreamer.new).layered(cut)

    events, ending, tap = layer_streamed(handler, layer_custom(JSON.parse(%(1))))

    # The events were delivered as they came; the answer the terminal carried is
    # replaced by the error, as upstream replaces that item.
    events.size.should eq(2)
    ending.should_not be_nil
    ending.as(Crig::ErrorReport).kind.should eq(Crig::ErrorKind::Cancelled)
    # The record holds the handler's real answer.
    tap.outcomes.size.should eq(1)
    tap.outcomes.first.as(Crig::Effect::Outcome).kind.completion?.should be_true
  end

  # A replacement answer cannot follow events already delivered.
  it "refuses to replace a streamed answer with another answer" do
    swap = LayerPolicyProbe.new(
      "swap",
      after: ->(_answer : LayerAnswer) : LayerVerdict {
        LayerVerdict.replace(Crig::Effect::Outcome.custom(JSON.parse(%("late"))))
      },
    )
    handler = LayerBox.new(LayerStreamer.new).layered(swap)

    events, ending, _tap = layer_streamed(handler, layer_custom(JSON.parse(%(1))))

    events.size.should eq(2)
    report = ending.as(Crig::ErrorReport)
    report.kind.should eq(Crig::ErrorKind::Internal)
    report.message.includes?("layer `swap`").should be_true
  end
end

describe "a layer's vocabulary" do
  # Decisions and verdicts are data: a policy can be stored and read back.
  it "writes and reads a decision" do
    deny = LayerDecision.deny("no")
    deny.to_json.should eq(
      %({"decision":"deny","kind":"denied","retryable":false,"message":"no",) +
      %("code":null,"http_status":null,"refusal":false,"source_chain":[]}),
    )
    LayerDecision.from_json(deny.to_json).to_json.should eq(deny.to_json)

    LayerDecision.proceed.to_json.should eq(%({"decision":"proceed"}))
    LayerDecision.from_json(%({"decision":"proceed"})).kind.proceed?.should be_true

    # A patch carries the effect, flattened beside its own tag.
    patch = LayerDecision.patch(layer_custom(JSON.parse(%({"k":1}))))
    LayerDecision.from_json(patch.to_json).patched.should_not be_nil
    LayerDecision.from_json(patch.to_json).patched.try(&.payload).should eq(JSON.parse(%({"k":1})))
  end

  it "writes and reads a verdict" do
    # The variants are the pin's enum arms, chosen by the `verdict` tag.
    LayerVerdict.keep.to_json.should eq(%({"verdict":"keep"}))
    LayerVerdict.from_json(%({"verdict":"keep"})).should be_a(LayerVerdict::Keep)

    replaced = LayerVerdict.replace(Crig::Effect::Outcome.custom(JSON.parse(%({"k":1}))))
    replaced.to_json.should eq(%({"verdict":"replace","Ok":{"outcome":"custom","payload":{"k":1}}}))
    restored = LayerVerdict.from_json(replaced.to_json)
    restored.should be_a(LayerVerdict::Replace)
    restored.as(LayerVerdict::Replace).replacement
      .as(Crig::Effect::Outcome).custom.should eq(JSON.parse(%({"k":1})))

    refused = LayerVerdict.replace(Crig::ErrorReport.new(Crig::ErrorKind::Denied, "no"))
    LayerVerdict.from_json(refused.to_json).as(LayerVerdict::Replace).replacement
      .as(Crig::ErrorReport).kind.should eq(Crig::ErrorKind::Denied)

    # A replacement carries exactly one side.
    expect_raises(Exception) { LayerVerdict.from_json(%({"verdict":"replace"})) }
    expect_raises(Exception) do
      LayerVerdict.from_json(
        %({"verdict":"replace","Ok":{"outcome":"custom"},"Err":{"kind":"denied","message":"no"}}),
      )
    end
  end
end
