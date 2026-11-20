require "../../spec_helper"

# The pass-through wire (upstream `driver/local.rs`, #2538): the payload *is* the
# request, each frame is one `Step` of the reply, and the transport is the runtime
# itself — what a local runtime or an in-process model speaks.
#
# **One class per operation.** Upstream states it once as `Local<Op>` and bounds
# `Op: Operation<Emit = Free>`; Crystal resolves an operation's parts through a
# type parameter, so `Crig::Driver::Local(Operation)` holds the behavior — but a
# wire is reached through `W::Op` and a generic cannot alias its own parameter, so
# each operation states a four-line subclass (`spec/crig/driver/local_wire_spec.cr`
# does it for the guarded operation upstream's own driver test uses).
private alias LocalMode = Crig::Wire::Mode

# An operation that rejects an empty request, over a runtime that counts the
# requests it is sent: upstream `driver/tests.rs`'s `Guarded`, unchanged.
private alias LocalStep = Crig::Driver::Step(LocalGuarded, LocalGuarded::Event, LocalGuarded::End)

private class LocalGuarded < Crig::Wire::Operation
  alias Request = String
  alias Event = Crig::Wire::Infallible
  alias End = String
  alias Response = String
  alias Fold = Crig::Operation::Whole(LocalGuarded)

  def fold(request : Request, call : Crig::Wire::Call) : Fold
    Fold.new
  end

  def validate(request : Request) : Nil
    raise Crig::ProviderError.request("the request is empty") if request.empty?
  end
end

# The guarded operation's local wire: the one line a host writes per operation.
private class LocalGuardedWire < Crig::Driver::Local(LocalGuarded)
  alias Op = LocalGuarded
end

# The runtime itself: it counts the requests it is handed and answers each with
# the steps it was configured to deliver, or — as upstream's counting runtime
# does — with the request as its end.
private class LocalRuntime
  include Crig::Wire::Transport

  getter sent : Int32

  def initialize(@frames : Array(LocalStep)? = nil)
    @sent = 0
  end

  def send(payload : String, exchange : Crig::Wire::Exchange) : Crig::Wire::Opening(LocalStep)
    @sent += 1
    frames = @frames || [LocalStep.end_value(payload)]
    Crig::Wire::Opening.ready(
      Crig::Wire::Opened(LocalStep).new(frames),
    )
  end
end

private def local_model(runtime : LocalRuntime, wire = LocalGuardedWire.new("guarded")) : Crig::Driver::Model(LocalGuardedWire, LocalRuntime)
  Crig::Driver::Model.new(wire.as(LocalGuardedWire), runtime)
end

describe "a local wire" do
  it "describes itself: a name, a model id when it addresses one, and capabilities" do
    wire = LocalGuardedWire.new("local")
    described = wire.describe
    described.name.should eq("local")
    described.model.should be_nil
    described.capabilities.max_documents.should eq(0)

    wire.with_id("model").describe.model.should eq("model")
    # Upstream's doctest: `Local::<Embedding>::new("local").with_capabilities(
    # Capabilities::embedding(8, 3))` reports a batch limit and a width.
    embedding = Crig::Driver::LocalEmbedding.new("local")
      .with_capabilities(Crig::Wire::Capabilities.embedding(8, 3))
    embedding.describe.capabilities.max_documents.should eq(8)
    embedding.describe.capabilities.ndims.should eq(3)
    # The builders copy: the wire that was asked for a model keeps its own name.
    wire.describe.model.should be_nil
  end

  it "hands the request through as the payload in both modes" do
    wire = LocalGuardedWire.new("local")

    wire.encode("hello", LocalMode::Unary).should eq("hello")
    wire.encode("hello", LocalMode::Streaming).should eq("hello")
  end

  it "sends a request the operation accepts, and never one it rejects" do
    runtime = LocalRuntime.new
    model = local_model(runtime)

    error = expect_raises(Crig::ProviderError) { model.call("") }
    error.kind.should eq(Crig::ErrorKind::Request)
    expect_raises(Crig::ProviderError) { model.stream("") }
    runtime.sent.should eq(0)

    response = model.call("hello")
    response.should eq("hello")
    runtime.sent.should eq(1)
  end

  it "writes every step of the reply as it arrived" do
    runtime = LocalRuntime.new([
      LocalStep.unknown(Crig::Streaming::UnknownPayload.new(JSON.parse(%({"x":1})))),
      LocalStep.end_value("done"),
    ])
    model = local_model(runtime)

    streamed = model.stream("hello")
    item = streamed.next_item
    raise "expected the unmodeled payload" unless item

    # The unmodeled payload reached the consumer as an unknown item, and the
    # runtime's end is the response the stream folds.
    item.kind.unknown?.should be_true
    item.unknown.not_nil!.value.should eq(JSON.parse(%({"x":1})))
    streamed.next_item.should be_nil
    streamed.finish.should eq("done")
  end

  it "folds a reply whose runtime ends it" do
    runtime = LocalRuntime.new([LocalStep.end_value("done")])
    local_model(runtime).call("hello").should eq("done")
  end

  it "reports a reply the runtime never ends as truncated" do
    runtime = LocalRuntime.new([
      LocalStep.unknown(Crig::Streaming::UnknownPayload.new(JSON.parse(%({"x":1})))),
    ])
    error = expect_raises(Crig::ProviderError) { local_model(runtime).call("hello") }
    error.truncated?.should be_true
  end
end
