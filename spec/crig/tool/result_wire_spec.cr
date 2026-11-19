require "../../spec_helper"

# A tool result's wire form (upstream `tool::ToolResult`, #2538). Upstream's
# serde is `#[serde(transparent)]` over a private `ToolDisposition` tagged
# `status`/`value` with `snake_case` names, so the result *is* a `{status,
# value}` envelope and nothing else. The tag is the disposition, not the
# telemetry status: a refusal writes `refused` while `status_name` reports
# `denied`.
private alias ToolResult = Crig::Tool::ToolResult
private alias ToolOutput = Crig::Tool::ToolOutput
private alias ToolExecutionError = Crig::Tool::ToolExecutionError
private alias ToolErrorKind = Crig::Tool::ToolErrorKind

describe "a tool result's wire form" do
  it "writes a success as its status and its output" do
    ToolResult.success(ToolOutput.text("done")).to_json.should eq(
      %({"status":"success","value":[{"type":"text","text":"done"}]}),
    )
  end

  it "writes a failure as its status and the failure's own fields" do
    error = ToolExecutionError.rate_limited("operator message")
      .with_model_feedback("slow down")
      .with_retryable(false)
      .with_code("RATE_42")
      .with_http_status(429)

    ToolResult.failed(error).to_json.should eq(
      %({"status":"error","value":{"kind":"rate_limited","message":"operator message",) +
      %("model_output":[{"type":"text","text":"slow down"}],"retryable":false,) +
      %("code":"RATE_42","http_status":429,"refusal":false}}),
    )
  end

  it "writes a refusal under its own tag, not the telemetry status" do
    refused = ToolResult.failed(ToolExecutionError.refused("declined"))

    # The two names differ on purpose: `status_name` reports the telemetry
    # disposition, the wire its own tag.
    refused.status_name.should eq("denied")
    refused.to_json.should eq(
      %({"status":"refused","value":{"kind":"permission_denied","message":"declined",) +
      %("model_output":[{"type":"text","text":"declined"}],"retryable":false,) +
      %("code":null,"http_status":null,"refusal":true}}),
    )
  end

  it "writes a skip as its status and its reason" do
    ToolResult.skipped("policy").to_json.should eq(
      %({"status":"skipped","value":[{"type":"text","text":"policy"}]}),
    )
  end

  it "reads every disposition back" do
    success = ToolResult.from_json(
      %({"status":"success","value":[{"type":"text","text":"done"}]}),
    )
    success.success?.should be_true
    success.output.as_text.should eq("done")
    success.error.should be_nil

    skipped = ToolResult.from_json(
      %({"status":"skipped","value":[{"type":"text","text":"policy"}]}),
    )
    skipped.skipped?.should be_true
    skipped.output.as_text.should eq("policy")

    failure = ToolResult.from_json(
      %({"status":"error","value":{"kind":"rate_limited","message":"operator message",) +
      %("model_output":[{"type":"text","text":"slow down"}],"retryable":false,) +
      %("code":"RATE_42","http_status":429,"refusal":false}}),
    )
    failure.error?.should be_true
    failure.output.as_text.should eq("slow down")
    failure.error.try(&.kind).should eq(ToolErrorKind::RateLimited)
    failure.error.try(&.message).should eq("operator message")
    failure.error.try(&.retryable).should eq(false)
    failure.error.try(&.code).should eq("RATE_42")
    failure.error.try(&.http_status).should eq(429)
    failure.error.try(&.refusal?).should be_false

    refused = ToolResult.from_json(
      %({"status":"refused","value":{"kind":"permission_denied","message":"declined",) +
      %("model_output":[{"type":"text","text":"declined"}],"retryable":false,) +
      %("code":null,"http_status":null,"refusal":true}}),
    )
    refused.refused?.should be_true
    refused.error?.should be_false
    refused.refusal.try(&.refusal?).should be_true
    refused.output.as_text.should eq("declined")
  end

  it "restores the disposition from the tag, not from the error's refusal flag" do
    # Upstream's tag is the disposition, so a payload that says `error` stays an
    # execution error even when its envelope carries the refusal flag.
    tagged_error = ToolResult.from_json(
      %({"status":"error","value":{"kind":"permission_denied","message":"declined",) +
      %("model_output":[{"type":"text","text":"declined"}],"retryable":false,) +
      %("code":null,"http_status":null,"refusal":true}}),
    )

    tagged_error.error?.should be_true
    tagged_error.refused?.should be_false
    tagged_error.is_error_kind(ToolErrorKind::PermissionDenied).should be_true
  end

  it "keeps the status and the failure's fields on the wire, never its source" do
    # Upstream: `tool_result_wire_form_keeps_status_and_error_fields_but_not_source`.
    # A source is live process state and does not cross a wire, and a failure
    # built with no explicit presentation carries its message as the
    # model-visible output, which is upstream's constructor invariant.
    error = ToolExecutionError.new(ToolErrorKind::Provider, "boom")
      .with_source(Exception.new("disk"))
      .with_retryable(true)

    result = ToolResult.failed(error)
    payload = JSON.parse(result.to_json)

    payload["status"].as_s.should eq("error")
    payload["value"]["kind"].as_s.should eq("provider")
    payload["value"]["retryable"].as_bool.should be_true
    payload["value"]["model_output"].should eq(JSON.parse(%([{"type":"text","text":"boom"}])))
    payload["value"].as_h.has_key?("source").should be_false

    restored = ToolResult.from_json(result.to_json)
    restored.error?.should be_true
    restored.error.try(&.message).should eq("boom")
    restored.error.try(&.retryable).should eq(true)
    restored.error.try(&.source).should be_nil
    restored.output.as_text.should eq("boom")
  end

  it "round-trips structured model output, which has no literal feedback" do
    output = ToolOutput.json(JSON.parse(%({"error":"invalid region"})))
    result = ToolResult.failed(
      ToolExecutionError.invalid_args("region was invalid").with_model_output(output),
    )

    restored = ToolResult.from_json(result.to_json)
    restored.output.should eq(output)
    restored.error.try(&.model_output).should eq(output)
    restored.error.try(&.model_feedback).should be_nil
  end
end
