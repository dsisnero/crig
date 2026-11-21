require "../../spec_helper"

# The driver's handles ride on a call's context and nowhere else (upstream
# `tool/context/tests.rs::the_scope_is_not_data`): not on the wire, not in
# equality, and gone once cleared. The nested-inline half and the "no context
# leaks into the result" rule are already pinned by
# `spec/crig/serve/scopes_spec.cr`; this cell is the upstream one, whole.
private alias ScopeContext = Crig::Tool::ToolContext

describe ScopeContext do
  it "does not make a scope into data" do
    scoped = ScopeContext.new.with_scope(7)
    scoped.scope(Int32).should eq(7)
    # Another type is not the scope.
    scoped.scope(String).should be_nil
    # The scope is not part of equality: the context is its data.
    scoped.should eq(ScopeContext.new)
    # It is not in the durable snapshot either (the effect log's form).
    scoped.result_context.slots.should be_empty

    # A nested inline call keeps the scope.
    nested = scoped.for_dispatch
    nested.scope(Int32).should eq(7)

    scoped.clear_scope
    scoped.scope(Int32).should be_nil
    ScopeContext.new.scope(Int32).should be_nil
  end
end

# Upstream's rule, now the port's too: an inline execution runs against its own
# dispatch context and the caller accepts the result only when it finishes, so a
# tool that gives up mid-call leaves the caller's context exactly as it found it
# (upstream
# `tool/contextual/tests.rs::cancelling_inline_execution_preserves_the_callers_context`).
# **How the drop is stated:** upstream polls a pending future and drops it; this
# port has no future to drop mid-call — an inline execution runs to its end in one
# `#execute` — so the cell states what the drop protects: a raising tool consumes
# nothing and publishes nothing.
describe "an inline execution that gives up" do
  it "leaves the caller's context as it found it" do
    scope = "the caller's handle"
    context = ScopeContext.new.with_scope(scope)
    context.insert(1)
    context.insert_result(3)

    tool = Crig::DynamicTool.new(
      "mutate",
      "test context isolation",
      JSON.parse(%({"type":"object"})),
    ) do |_args, inner|
      # A tool that reads, writes and then fails: nothing it did may survive.
      inner.insert(2)
      inner.insert_result(4)
      raise "the tool gave up"
    end

    expect_raises(Exception, "the tool gave up") { tool.execute("{}", context) }

    context.get(Int32).should eq(1)
    context.result(Int32).should eq(3)
    context.scope(String).should eq(scope)
  end

  it "publishes a finished dispatch's result the caller accepts" do
    context = ScopeContext.new
    tool = Crig::DynamicTool.new(
      "publish",
      "test context isolation",
      JSON.parse(%({"type":"object"})),
    ) do |_args, inner|
      inner.insert_result(9)
      Crig::Tool::ToolResult.success(Crig::Tool::ToolOutput.text("ok"))
    end

    tool.execute("{}", context)
    context.result(Int32).should eq(9)
  end
end

describe "a dispatch's result" do
  it "publishes only what the caller accepts from a finished dispatch" do
    context = ScopeContext.new
    dispatched = context.for_dispatch
    dispatched.insert_result(9)

    # The caller's context is untouched until it accepts the dispatch's result.
    context.result(Int32).should be_nil
    context.accept_dispatch_result(dispatched)
    context.result(Int32).should eq(9)
  end
end
