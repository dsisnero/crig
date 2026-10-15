require "../spec_helper"

# Ported from `provider_response/tests.rs` (upstream #2582, #2631):
# `body_code`, `ProviderResponseError#machine_code`, `#is_retryable`,
# `#with_status`, and the status-based retryable verdict.
describe "ProviderResponseError machine code and retry verdict (v0.43)" do
  describe "body_code" do
    it "reads the first nonempty string at error.code, error.status, error.type" do
      Crig::ProviderResponseError
        .body_code(%({"error":{"code":"model_not_found","type":"invalid_request_error","message":"m"}}))
        .should eq("model_not_found")
      Crig::ProviderResponseError
        .body_code(%({"error":{"code":null,"type":"invalid_request_error","message":"m"}}))
        .should eq("invalid_request_error")
      Crig::ProviderResponseError
        .body_code(%({"error":{"code":404,"status":"NOT_FOUND","message":"m"}}))
        .should eq("NOT_FOUND")
      Crig::ProviderResponseError
        .body_code(%({"type":"error","error":{"type":"authentication_error","message":"m"}}))
        .should eq("authentication_error")
      Crig::ProviderResponseError.body_code(%({"error":"Specified model not found"})).should be_nil
      Crig::ProviderResponseError.body_code(%({"error":{"code":"","message":"m"}})).should be_nil
      Crig::ProviderResponseError.body_code("not json").should be_nil
      Crig::ProviderResponseError.body_code("").should be_nil
    end
  end

  it "prefers the transport code over the body's for machine_code" do
    bodied = Crig::ProviderResponseError.new(404, %({"error":{"code":"model_not_found","message":"m"}}))
    bodied.machine_code.should eq("model_not_found")
    bodied.code.should be_nil

    bodied.with_code("ResourceNotFoundException").machine_code.should eq("ResourceNotFoundException")
  end

  it "never retries a refusal, whatever its status or transport verdict" do
    Crig::ProviderResponseError.new(503, "blocked").with_refusal(true).retryable?.should be_false
    Crig::ProviderResponseError.without_status("blocked").with_transient(true).with_refusal(true).retryable?.should be_false
    Crig::ProviderResponseError.without_status("blocked").with_refusal(true).retryable?.should be_false
  end

  it "defers a success status to the transport verdict" do
    Crig::ProviderResponseError.without_status("blocked").with_transient(true).with_status(200).retryable?.should be_true
    Crig::ProviderResponseError.without_status("blocked").with_status(200).retryable?.should be_false
    Crig::ProviderResponseError.without_status("bad").with_transient(true).with_status(400).retryable?.should be_false
  end

  it "classifies a non-success status by retryable_status" do
    Crig::ProviderResponseError.retryable_status(nil).should be_false
    [408, 425, 429, 500, 503, 599].each do |status|
      Crig::ProviderResponseError.retryable_status(status).should be_true
    end
    [400, 401, 403, 404, 422, 600].each do |status|
      Crig::ProviderResponseError.retryable_status(status).should be_false
    end
    Crig::ProviderResponseError.new(500, "boom").retryable?.should be_true
    Crig::ProviderResponseError.new(404, "gone").retryable?.should be_false
  end

  it "fills an absent status but keeps one already captured" do
    Crig::ProviderResponseError.without_status("gone").with_status(429).status.should eq(429)
    Crig::ProviderResponseError.new(404, "gone").with_status(429).status.should eq(404)
    Crig::ProviderResponseError.without_status("gone").with_status(nil).status.should be_nil
  end

  it "makes a completion error retry by the provider response verdict" do
    error = Crig::Completion::CompletionError.new(
      "ProviderResponseError: slow down",
      Crig::Completion::CompletionError::Kind::ProviderResponse,
      provider_response: Crig::ProviderResponseError.new(429, "slow down"),
    )
    error.retryable?.should be_true

    refusal = Crig::Completion::CompletionError.new(
      "ProviderResponseError: blocked",
      Crig::Completion::CompletionError::Kind::ProviderResponse,
      provider_response: Crig::ProviderResponseError.new(503, "blocked").with_refusal(true),
    )
    refusal.retryable?.should be_false
  end
end
