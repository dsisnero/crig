require "../../spec_helper"

# A tool failure's wire form (ported from `error/tests.rs`'s
# `tool_retryability_has_one_answer_on_every_surface`,
# `tool_error_uses_override_then_kind_default` and
# `source_chain_is_outermost_first`, upstream #2589): the kind's default is the
# table every surface reads, an explicit override wins, and the report carries
# the tool's own classification inside `ErrorKind::Tool`.
private def tool_kinds : Array(Crig::Tool::ToolErrorKind)
  [
    Crig::Tool::ToolErrorKind::InvalidArgs,
    Crig::Tool::ToolErrorKind::Timeout,
    Crig::Tool::ToolErrorKind::Cancelled,
    Crig::Tool::ToolErrorKind::NotFound,
    Crig::Tool::ToolErrorKind::PermissionDenied,
    Crig::Tool::ToolErrorKind::RateLimited,
    Crig::Tool::ToolErrorKind::Provider,
    Crig::Tool::ToolErrorKind::Network,
    Crig::Tool::ToolErrorKind::Other,
  ]
end

describe Crig::Tool::ToolExecutionError do
  it "has one answer for retryability on every surface" do
    # The kind default is the table: `retryable`, `is_retryable?` and the wire
    # report agree for every kind, including the ones whose default is nil
    # (not retryable on the wire).
    tool_kinds.each do |kind|
      error = Crig::Tool::ToolExecutionError.new(kind, "x")
      expected = kind.default_retryable || false

      error.retryable.should eq(kind.default_retryable)
      error.is_retryable?.should eq(expected)
      error.report.retryable.should eq(expected)
    end

    provider = Crig::Tool::ToolExecutionError.new(Crig::Tool::ToolErrorKind::Provider, "x")
    provider.retryable.should be_nil
    provider.is_retryable?.should be_false
    provider.with_retryable(true).is_retryable?.should be_true
  end

  it "uses the override, then the kind's default" do
    timeout = Crig::Tool::ToolExecutionError.new(Crig::Tool::ToolErrorKind::Timeout, "slow")
    timeout.report.retryable.should be_true

    pinned = timeout.with_retryable(false)
    pinned.report.retryable.should be_false

    other = Crig::Tool::ToolExecutionError.new(Crig::Tool::ToolErrorKind::Other, "meh")
    other.report.retryable.should be_false

    report = Crig::Tool::ToolExecutionError.refused("no")
      .with_code("E1")
      .with_http_status(403)
      .report

    report.kind.should eq(Crig::ErrorKind::Tool)
    report.tool_kind.should eq(Crig::Tool::ToolErrorKind::PermissionDenied)
    report.refusal.should be_true
    report.code.should eq("E1")
    report.http_status.should eq(403)
    report.message.should eq("no")
  end

  it "lists the source chain outermost first" do
    inner = Exception.new("inner")
    outer = Exception.new("outer", inner)
    error = Crig::Tool::ToolExecutionError.new(Crig::Tool::ToolErrorKind::Other, "tool")
      .with_source(outer)

    report = error.report
    report.message.should eq("tool")
    report.source_chain.should eq(["outer", "inner"])
  end

  it "names its tool kind in the wire form" do
    report = Crig::Tool::ToolExecutionError.rate_limited("slow down").report

    JSON.parse(report.to_json)["kind"].should eq(JSON.parse(%({"tool":"rate_limited"})))

    restored = Crig::ErrorReport.from_json(report.to_json)
    restored.kind.should eq(Crig::ErrorKind::Tool)
    restored.tool_kind.should eq(Crig::Tool::ToolErrorKind::RateLimited)
    restored.retryable.should be_true
    restored.message.should eq("slow down")
    restored.to_json.should eq(report.to_json)
  end

  it "refuses a tool report that names no tool kind" do
    expect_raises(ArgumentError, /tool kind/) do
      Crig::ErrorReport.new(Crig::ErrorKind::Tool, "nameless")
    end

    expect_raises(ArgumentError, /tool kind/) do
      Crig::ErrorReport.new(Crig::ErrorKind::Other, "wrong", tool_kind: Crig::Tool::ToolErrorKind::Timeout)
    end
  end
end
