require "../../spec_helper"

# The runtime handles a driver lends to a dispatch (upstream `Dispatch::scopes`
# and `ToolContext::scopes`, #2538): a nested call reads one by type, the handles
# last exactly as long as the call, and what a tool publishes comes back beside
# the dispatch rather than inside its answer.
private alias ScopeDispatch = Crig::Serve::Dispatch
private alias ScopeId = Crig::Effect::EffectId
private alias ScopeToolContext = Crig::Tool::ToolContext
private alias ScopePublished = Crig::Tool::PublishedContext

# A runtime handle of the kind a driver attaches: the spec's own type, which no
# part of the port knows about.
private class ScopeHandle
  getter label : String

  def initialize(@label : String)
  end
end

describe "a dispatch's scopes" do
  it "lends a handle a nested call can read by type" do
    handle = ScopeHandle.new("runtime")
    dispatch = ScopeDispatch.new(ScopeId.from_raw(1_u64), false).with_scope(handle)

    # The attached object itself, not a copy, and an unattached type is a miss.
    dispatch.scope(ScopeHandle).should be(handle)
    dispatch.scope(String).should be_nil
    dispatch.scopes.size.should eq(1)
    dispatch.scopes.empty?.should be_false
  end

  it "forwards every handle to an inner dispatch" do
    handle = ScopeHandle.new("runtime")
    dispatch = ScopeDispatch.new(ScopeId.from_raw(1_u64), false).with_scope(handle)

    inner = dispatch.for_inner

    inner.scope(ScopeHandle).should be(handle)
    inner.scopes.size.should eq(1)
  end

  # A reader asks for a type, so the first handle of that type is the one it gets.
  it "keeps the first handle of a type when several are attached" do
    first = ScopeHandle.new("first")
    second = ScopeHandle.new("second")
    dispatch = ScopeDispatch.new(ScopeId.from_raw(1_u64), false)
      .with_scope(first)
      .with_scope(second)

    dispatch.scope(ScopeHandle).should be(first)
    dispatch.scopes.size.should eq(2)
  end
end

describe "a tool context's scopes" do
  it "carries the driver's handles for the length of a call" do
    handle = ScopeHandle.new("runtime")
    dispatch = ScopeDispatch.new(ScopeId.from_raw(1_u64), false).with_scope(handle)

    inbound = ScopeToolContext.new
    inbound.insert("caller")
    context = inbound.for_dispatch.with_scopes(dispatch.scopes)

    context.scope(ScopeHandle).should be(handle)
    context.get(String).should eq("caller")

    # The call is over: the handles go, the caller's inbound values stay.
    context.clear_scope
    context.scope(ScopeHandle).should be_nil
    context.get(String).should eq("caller")
  end

  it "attaches one handle at a time too" do
    handle = ScopeHandle.new("runtime")
    context = ScopeToolContext.new.with_scope(handle)

    context.scope(ScopeHandle).should be(handle)
    context.scope(String).should be_nil
  end
end

describe "a tool's published context" do
  it "hands what a tool published back beside the dispatch" do
    published = ScopePublished.new
    context = ScopeToolContext.new
    context.insert("value")
    context.insert_result("metadata")
    context.with_scope(ScopeHandle.new("runtime"))

    published.publish(context)

    taken = published.take
    taken.should_not be_nil
    # Publication is data again: the handles are dropped before the result is
    # kept, so a recorder never holds a runtime handle.
    taken.try(&.scope(ScopeHandle)).should be_nil
    taken.try(&.get(String)).should eq("value")
    taken.try(&.result(String)).should eq("metadata")
    # Taking it is consuming it.
    published.take.should be_nil
  end

  it "replaces what was published before" do
    published = ScopePublished.new
    first = ScopeToolContext.new
    first.insert("first")
    published.publish(first)
    second = ScopeToolContext.new
    second.insert("second")
    published.publish(second)

    published.take.try(&.get(String)).should eq("second")
  end
end

describe "a tool context's durable output" do
  it "restores durable output while keeping this dispatch's inbound values" do
    previous = ScopeToolContext.new
    previous.insert_result("older")
    snapshot = previous.result_context

    restored = ScopeToolContext.new
    restored.insert("inbound")
    restored.with_result_context(snapshot)

    restored.result(String).should eq("older")
    restored.get(String).should eq("inbound")
    # Exactly what the snapshot held, and nothing of the other context.
    restored.result_context.to_json.should eq(snapshot.to_json)
  end
end
