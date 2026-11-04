require "../../spec_helper"

module Crig::Completion
  describe PromptError do
    it "memory_error surfaces a MemoryError as PromptError" do
      mem_err = Crig::Memory::MemoryError.backend("Database connection failed")
      err = PromptError.memory_error(mem_err)

      err.kind.memory_error?.should be_true
      err.message.to_s.should contain("Database connection failed")
    end

    it "memory_error carries the source error" do
      mem_err = Crig::Memory::MemoryError.backend("timeout", detail: "redis timeout")
      err = PromptError.memory_error(mem_err)

      err.message.to_s.should contain("MemoryError")
      err.message.to_s.should contain("timeout")
    end

    # A failure crossed the bus as a report (upstream `PromptError::Report`,
    # rig-agent `run/response.rs`): the report *is* the message, and what it
    # preserved — status, body, request id, headers — is readable through the
    # prompt error exactly as through the error it came from.
    it "carries a wire report as the report it is" do
      report = Crig::ErrorReport.new(Crig::ErrorKind::ProviderResponse, "slow down, retry later")
        .with_retryable(true)
        .with_http_status(429)
        .with_request_id("req_1")
        .with_provider_response(
          Crig::ProviderResponseError.new(status: 429, body: %({"error":"slow down"}))
            .with_provider_request_id("req_1")
            .with_headers(HTTP::Headers{"retry-after" => "7"}),
        )

      error = PromptError.report(report)

      error.kind.should eq(PromptError::Kind::Report)
      # Upstream's display is the report's message, with no prefix of its own.
      error.message.should eq("slow down, retry later")
      error.report.should eq(report)
      error.provider_response_status.should eq(429)
      error.provider_response_body.should eq(%({"error":"slow down"}))
      error.provider_request_id.should eq("req_1")
      error.provider_response_headers.try(&.["retry-after"]?).should eq("7")
    end

    it "reports a malformed tool input as a response report" do
      error = PromptError.malformed_tool_input("lookup", "unexpected end")

      error.kind.should eq(PromptError::Kind::Report)
      report = error.report.should_not be_nil
      report.kind.should eq(Crig::ErrorKind::Response)
      report.message.should eq(
        "tool call `lookup` arrived with malformed JSON input: unexpected end"
      )
      report.retryable?.should be_false
      error.provider_response_body.should be_nil
    end

    it "forwards a wrapped completion error's reply" do
      completion_error = CompletionError.from_http_response(503, "down")
      error = PromptError.completion_error(completion_error)

      error.kind.should eq(PromptError::Kind::CompletionError)
      error.provider_response_status.should eq(503)
      error.provider_response_body.should eq("down")
    end
  end
end
