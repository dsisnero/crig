require "../../../spec_helper"

# Copilot's GitHub-token authentication records (upstream
# `providers/copilot/auth/native/tests.rs`, #2538): only an auth-shaped failure
# retries with a fresh access token, the device-flow poll interval is clamped and
# backs off rather than hammering, a terminal error ends the flow with the
# endpoint's own words, and a cached API key is reused only for the bootstrap
# token it was minted from.
private alias CopilotAuth = Crig::Providers::Copilot::OAuth

describe "Copilot auth records" do
  it "reads the dynamic API base a record names" do
    record = CopilotAuth::CopilotApiKeyRecord.from_json(%({
      "token":"copilot-token",
      "expires_at":1775791135,
      "endpoints":{"api":"https://api.individual.githubcopilot.com"}
    }))

    record.api_base.should eq("https://api.individual.githubcopilot.com")
  end

  it "clamps the poll interval to at least a second, defaulting to five" do
    CopilotAuth.normalize_poll_interval_seconds(nil).should eq(5_u64)
    CopilotAuth.normalize_poll_interval_seconds(0_u64).should eq(1_u64)
    CopilotAuth.normalize_poll_interval_seconds(9_u64).should eq(9_u64)
  end

  it "keeps polling while pending and backs off when GitHub says so" do
    CopilotAuth.next_poll_interval_seconds(5_u64, "authorization_pending", nil)
      .should eq(5_u64)
    CopilotAuth.next_poll_interval_seconds(5_u64, "slow_down", nil)
      .should eq(10_u64)
  end

  it "ends the flow on a terminal error, with the endpoint's words" do
    denied = expect_raises(CopilotAuth::AuthError) do
      CopilotAuth.next_poll_interval_seconds(5_u64, "access_denied", nil)
    end
    denied.message.should eq("GitHub device authorization was denied")

    unknown = expect_raises(CopilotAuth::AuthError) do
      CopilotAuth.next_poll_interval_seconds(
        5_u64, "device_flow_disabled", "OAuth app device flow is disabled",
      )
    end
    unknown.message.should eq(
      "GitHub device authorization failed: device_flow_disabled (OAuth app device flow is disabled)",
    )

    expired = expect_raises(CopilotAuth::AuthError) do
      CopilotAuth.next_poll_interval_seconds(5_u64, "expired_token", nil)
    end
    expired.message.should eq("GitHub device authorization expired before it completed")
  end

  it "retries with a fresh access token only on an auth-shaped failure" do
    CopilotAuth.should_retry_with_fresh_access_token_status?(401).should be_true
    CopilotAuth.should_retry_with_fresh_access_token_status?(403).should be_true
    CopilotAuth.should_retry_with_fresh_access_token_status?(502).should be_false
    CopilotAuth.should_retry_with_fresh_access_token_status?(nil).should be_false
  end

  it "reuses a cached API key only for the bootstrap token it was minted from" do
    record = record_for("github-token-a")

    record.can_reuse_for_bootstrap_token?("github-token-a").should be_true
    record.can_reuse_for_bootstrap_token?("github-token-b").should be_false

    # An OAuth sign-in without a bootstrap token cannot tell them apart, so it
    # reuses the key; one that names a token must match it.
    record.can_reuse_for_oauth?(nil).should be_true
    record.can_reuse_for_oauth?("github-token-a").should be_true
    record.can_reuse_for_oauth?("github-token-b").should be_false
  end

  it "never reuses a key that has expired or is blank" do
    record = CopilotAuth::CopilotApiKeyRecord.new(
      token: "copilot-token",
      expires_at: 1_i64,
      bootstrap_token_fingerprint: CopilotAuth.bootstrap_token_fingerprint("github-token-a"),
    )
    record.can_reuse_for_oauth?(nil).should be_false

    blank = CopilotAuth::CopilotApiKeyRecord.new(token: "   ", expires_at: Int64::MAX)
    blank.can_reuse_for_oauth?(nil).should be_false
  end
end

private def record_for(bootstrap_token : String) : Crig::Providers::Copilot::OAuth::CopilotApiKeyRecord
  Crig::Providers::Copilot::OAuth::CopilotApiKeyRecord.new(
    token: "copilot-token",
    expires_at: Int64::MAX,
    bootstrap_token_fingerprint: Crig::Providers::Copilot::OAuth.bootstrap_token_fingerprint(bootstrap_token),
  )
end
