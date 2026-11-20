require "../../spec_helper"

# Ported from the upstream driver test
# `a_request_the_operation_rejects_never_reaches_the_transport` (upstream
# #2538): an operation's `validate` runs before the request is encoded, so a
# rejected request fails every entry to the driver without a send, while an
# accepted one is sent exactly once.
#
# The guarded operation is served over the **real local wire**, as upstream's cell
# builds it (`Model::new(Local::<Guarded>::new("guarded"), runtime)`): the runtime
# is the transport, and its answer is one step carrying the request it was handed.
private alias ValidationStep = Crig::Driver::Step(
  WireSpecGuardedOp,
  WireSpecGuardedOp::Event,
  WireSpecGuardedOp::End,
)

# The guarded operation's local wire: the subclass a host states per operation.
private class ValidationGuardedWire < Crig::Driver::Local(WireSpecGuardedOp)
  alias Op = WireSpecGuardedOp
end

# The runtime: it counts the requests it is handed and ends each reply with one.
private class ValidationRuntime
  include Crig::Wire::Transport

  getter sent : Int32

  def initialize
    @sent = 0
  end

  def send(
    payload : WireSpecGuardedOp::Request,
    exchange : Crig::Wire::Exchange,
  ) : Crig::Wire::Opening(ValidationStep)
    @sent += 1
    Crig::Wire::Opening.ready(
      Crig::Wire::Opened(ValidationStep).new([ValidationStep.end_value(WireSpecStampedAnswer.new(payload))]),
    )
  end
end

describe "Driver request validation (v0.43)" do
  it "rejects a request before the transport is called" do
    runtime = ValidationRuntime.new
    model = Crig::Driver::Model.new(ValidationGuardedWire.new("guarded"), runtime)

    expect_raises(Crig::ProviderError, "RequestError: the request is empty") do
      model.call("")
    end
    expect_raises(Crig::ProviderError, "RequestError: the request is empty") do
      model.stream("")
    end
    # The erased handle rejects it too, and nothing reached the runtime.
    erased = model.erase
    expect_raises(Crig::ProviderError) { erased.call("") }
    expect_raises(Crig::ProviderError) { erased.stream("") }
    runtime.sent.should eq(0)
  end

  it "sends a request the operation accepts" do
    runtime = ValidationRuntime.new
    model = Crig::Driver::Model.new(ValidationGuardedWire.new("guarded"), runtime)

    response = model.call("hello")

    response.should be_a(WireSpecStampedAnswer)
    response.text.should eq("hello")
    runtime.sent.should eq(1)
  end

  it "accepts every request when an operation declares no validation" do
    transport = WireSpecCountingTransport.new
    model = Crig::Driver::Model.new(WireSpecDocWire.new, transport)

    model.call("anything").text.should eq("hello")
    transport.sent.should eq(1)
  end
end
