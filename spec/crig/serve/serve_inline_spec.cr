require "../../spec_helper"

# Serving one effect with no driver at all (upstream `serve::serve_inline` /
# `serve_inline_with`, #2538): the caller builds the dispatch, attaches whatever
# scopes the call runs with, asks the erased handler, and folds the reply to its
# answer. It is the path a host takes when it holds a handler and nothing
# dispatches for it — the port's own dispatch model, stated as a helper.
private alias InlineBox = Crig::Serve::ErasedHandler
private alias InlineKind = Crig::Effect::EffectKind
private alias InlineDispatch = Crig::Serve::Dispatch
private alias InlineDescriptor = Crig::Effect::HandlerDescriptor
private alias InlineAnswer = Crig::Effect::Outcome | Crig::ErrorReport

private def inline_json(source : String) : JSON::Any
  JSON.parse(source)
end

private def inline_custom(payload : JSON::Any) : InlineKind
  InlineKind.custom("test", payload)
end

private def inline_descriptor(key : String) : InlineDescriptor
  InlineDescriptor.new(
    Crig::Effect::HandlerKey.from(key),
    Crig::Effect::FamilyDescriptor.custom("test"),
  )
end

# Answers a custom effect with the payload it was given, and remembers the
# dispatch it saw.
private class InlineEcho < Crig::Serve::Serve
  getter last : InlineDispatch?

  def initialize
    @last = nil
  end

  def descriptor : InlineDescriptor
    inline_descriptor("echo")
  end

  def serve(kind : InlineKind, dispatch : InlineDispatch) : Crig::Serve::Reply
    @last = dispatch
    payload = kind.payload
    return Crig::Serve::Reply.failure(Crig::ErrorReport.new(Crig::ErrorKind::Internal, "no payload")) unless payload

    Crig::Serve::Reply.outcome(Crig::Effect::Outcome.custom(payload))
  end
end

# Answers with a streamed reply built by the writer.
private class InlineStreamer < Crig::Serve::Serve
  def descriptor : InlineDescriptor
    inline_descriptor("streamer")
  end

  def serve(kind : InlineKind, dispatch : InlineDispatch) : Crig::Serve::Reply
    Crig::Serve::Reply.written(Crig::Completion::Origin.new("test.api", "inline", "model")) do |writer|
      writer.text("inline")
      writer.finish(Crig::Operation::Finish.new)
    end
  end
end

# Denies everything before the handler runs, recording what it saw.
private class InlineGate < Crig::Serve::Intercept
  getter seen : Array(String)

  def initialize
    @seen = [] of String
  end

  def name : String
    "gate"
  end

  def before(id : Crig::Effect::EffectId, kind : InlineKind) : Crig::Serve::Decision
    @seen << kind.name
    Crig::Serve::Decision.deny("inline too")
  end

  def after(
    id : Crig::Effect::EffectId,
    kind : InlineKind,
    answer : Crig::Effect::Outcome | Crig::ErrorReport,
  ) : Crig::Serve::Verdict
    Crig::Serve::Verdict.keep
  end
end

describe "serving inline" do
  it "answers a handler's unary outcome without a driver" do
    handler = InlineBox.new(InlineEcho.new)
    answer = Crig::Serve.serve_inline(handler, inline_custom(inline_json(%({"a":1}))))

    outcome = answer.as(Crig::Effect::Outcome)
    outcome.family.should eq(Crig::Effect::EffectFamily::Custom)
    outcome.custom.should eq(inline_json(%({"a":1})))
  end

  it "uses a dispatch with no streaming verdict and no scopes" do
    echo = InlineEcho.new
    handler = InlineBox.new(echo)
    Crig::Serve.serve_inline(handler, inline_custom(inline_json(%({"a":1}))))

    dispatch = echo.last.not_nil!
    dispatch.stream?.should be_false
    dispatch.scopes.size.should eq(0)
  end

  it "attaches the scopes the call runs with" do
    echo = InlineEcho.new
    handler = InlineBox.new(echo)
    marker = "a runtime handle"
    Crig::Serve.serve_inline_with(
      handler,
      inline_custom(inline_json(%({"a":1}))),
      [Crig::Tool::ScopeOf(String).new(marker)] of Crig::Tool::ScopeBox,
    )

    dispatch = echo.last.not_nil!
    dispatch.scope(String).should eq(marker)
  end

  it "folds a streamed reply to the answer it ends with" do
    handler = InlineBox.new(InlineStreamer.new)
    answer = Crig::Serve.serve_inline(handler, inline_custom(inline_json(%({"a":1}))))

    outcome = answer.as(Crig::Effect::Outcome)
    response = outcome.completion.not_nil!
    response.provider.should eq("inline")
    response.choice.first.text.not_nil!.text.should eq("inline")
  end

  it "reports a layer's denial before the handler or the record" do
    gate = InlineGate.new
    layered = InlineBox.new(InlineEcho.new).layered(gate)
    answer = Crig::Serve.serve_inline(layered, inline_custom(inline_json(%({"a":1}))))

    report = answer.as(Crig::ErrorReport)
    report.kind.should eq(Crig::ErrorKind::Denied)
  end
end
