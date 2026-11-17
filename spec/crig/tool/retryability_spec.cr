require "../../spec_helper"

# Ported from `error/tests.rs` (`tool_error_uses_override_then_kind_default`
# and `tool_retryability_has_one_answer_on_every_surface`, upstream #2582): the
# retry verdict a tool failure states has one answer on every surface — the
# value it stores, the predicate a caller reads, and the report it crosses a
# wire boundary with — and an explicit override wins over the kind's default.
module Crig::Tool
  describe ToolExecutionError do
    it "uses the override, then the kind's default, for its verdict" do
      ToolExecutionError.timeout("slow").report.retryable.should be_true
      ToolExecutionError.timeout("slow").with_retryable(false).report.retryable.should be_false
      ToolExecutionError.other("meh").report.retryable.should be_false

      report = ToolExecutionError.refused("no")
        .with_code("E1")
        .with_http_status(403)
        .report

      report.kind.should eq(Crig::ErrorKind::Tool)
      report.tool_kind.should eq(ToolErrorKind::PermissionDenied)
      report.refusal.should be_true
      report.code.should eq("E1")
      report.http_status.should eq(403)
    end

    it "answers the same retryability on every surface it exposes" do
      ToolErrorKind.values.each do |kind|
        error = ToolExecutionError.new(kind, "x")
        expected = kind.default_retryable || false

        # The stored value is the kind's own default (nil for a kind that
        # leaves the decision to the tool), the predicate and the report are
        # that default with nil read as "not retryable on the wire".
        error.retryable.should eq(kind.default_retryable)
        error.is_retryable?.should eq(expected)
        error.report.retryable.should eq(expected)
      end

      provider = ToolExecutionError.provider("x")
      provider.retryable.should be_nil
      provider.is_retryable?.should be_false
      provider.with_retryable(true).is_retryable?.should be_true
    end
  end
end
