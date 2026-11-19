require "../../spec_helper"

# The context for one effect dispatch (upstream `serve::Dispatch`, #2538): the
# effect's id, whether the consumer asked for a stream, the provider observation
# context it was given, the scopes a runtime attached, and the shared slot a
# layer's replacement verdict is named in.
private alias Dispatch = Crig::Serve::Dispatch
private alias EffectId = Crig::Effect::EffectId
private alias AdapterContext = Crig::Observe::AdapterContext
private alias ObservationLog = Crig::Observe::ObservationLog
private alias Subject = Crig::Observe::Subject

describe "a dispatch" do
  it "names the effect and whether the consumer asked for a stream" do
    unary = Dispatch.new(EffectId.from_raw(1_u64), false)
    streamed = Dispatch.new(EffectId.from_raw(2_u64), true)

    unary.id.should eq(EffectId.from_raw(1_u64))
    unary.stream?.should be_false
    streamed.stream?.should be_true
  end

  it "forwards the observation context inward, and an explicit one wins" do
    log = ObservationLog.new
    implicit = AdapterContext.new(log, Subject.scoped("run-1"), "from-run")
    explicit = AdapterContext.new(log, Subject.scoped("run-1"), "from-caller")

    dispatch = Dispatch.new(EffectId.from_raw(1_u64), false)
      .with_adapter_context(implicit)
      .with_adapter_context(explicit)

    dispatch.adapter_context.try(&.operation).should eq("from-caller")
    dispatch.explicit_adapter_context?.should be_true

    # A layer's inner dispatch carries the same context, so the facts of one
    # send cannot split across layers.
    dispatch.for_inner.adapter_context.try(&.operation).should eq("from-caller")
  end

  it "shares the replacement slot with every inner dispatch" do
    dispatch = Dispatch.new(EffectId.from_raw(1_u64), false)
    inner = dispatch.for_inner

    # Nothing replaced the answer yet.
    dispatch.replaced_by.should be_nil
    inner.replaced_by.should be_nil

    # A layer names itself on the way out; the driver reads the slot from the
    # dispatch it built, so an inner verdict is visible outside.
    inner.replacement!("audit")
    dispatch.replaced_by.should eq("audit")
    inner.replaced_by.should eq("audit")

    # The outermost layer to say so is the one the consumer's answer is from.
    dispatch.replacement!("outermost")
    inner.replaced_by.should eq("outermost")
  end
end
