require "../../spec_helper"

# Ported from the `envelope_is_classified_cloneable_downcastable_and_redacted`
# cell of `tool/result/tests.rs` (upstream #2589).
private class SecretDetailSource < Exception
  def initialize
    super("secret detail")
  end
end

describe Crig::Tool::ToolExecutionError do
  it "is classified, source-inspectable, and redacted in its debug rendering" do
    error = Crig::Tool::ToolExecutionError.provider("operator message")
      .with_model_feedback("safe feedback")
      .with_http_status(503)
      .with_source(SecretDetailSource.new)

    error.kind.should eq(Crig::Tool::ToolErrorKind::Provider)
    error.model_feedback.should eq("safe feedback")
    error.http_status.should eq(503)
    error.source.should be_a(SecretDetailSource)

    debug = error.inspect
    debug.should_not contain("secret detail")
    debug.should_not contain("safe feedback")
    debug.should_not contain("operator message")
    debug.should contain("model_output: \"<redacted>\"")
    debug.should contain("source_configured: true")
  end
end
