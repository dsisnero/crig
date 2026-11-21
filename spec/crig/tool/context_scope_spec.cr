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

# **The isolation gap, registered not waved through.** Upstream's inline execution
# runs the tool against its own dispatch context (`context.for_dispatch()`) and
# accepts the result explicitly, so a tool that gives up mid-call leaves the
# caller's inbound values, its prior result and its scope untouched
# (`tool/contextual/tests.rs::cancelling_inline_execution_preserves_the_callers_context`).
# This port hands `ToolDyn#execute` the caller's context directly, so a failing
# tool's writes survive — `plans/v43.md` Phase 12 carries the work item with the
# seam (`DynamicTool#execute` and the other `ToolDyn` implementations) and
# `spec/crig/tool/context_scope_spec.cr` keeps the accepted-result half that does
# hold today.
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
