require "../../../spec_helper"

# ChatGPT's device-code authentication records (upstream
# `providers/chatgpt/auth/native/tests.rs`, #2538): the device code's interval
# arrives as a number or as a string, a refresh that omits the refresh token keeps
# the cached one, and a refresh failure is only a re-authentication when the grant
# itself is dead — with its error described the way the OAuth endpoint stated it.
private alias ChatGPTAuth = Crig::Providers::ChatGPT::OAuth

describe "ChatGPT auth records" do
  it "reads a numeric device-code interval" do
    response = ChatGPTAuth::DeviceCodeResponse.from_json(%({
      "device_auth_id":"deviceauth_123",
      "user_code":"ABCD-EFGH",
      "interval":5
    }))

    response.interval.should eq(5)
  end

  it "reads a device-code interval the endpoint spelled as a string" do
    response = ChatGPTAuth::DeviceCodeResponse.from_json(%({
      "device_auth_id":"deviceauth_123",
      "user_code":"ABCD-EFGH",
      "interval":"5"
    }))

    response.interval.should eq(5)
  end

  it "treats only a dead grant as needing re-authentication" do
    # 400/401 with `invalid_grant`: the grant is dead, so sign in again.
    ChatGPTAuth.should_reauthenticate_after_refresh?(400, "invalid_grant").should be_true
    ChatGPTAuth.should_reauthenticate_after_refresh?(401, "invalid_grant").should be_true
    # A gateway failure is not the grant's verdict, whatever it carries.
    ChatGPTAuth.should_reauthenticate_after_refresh?(502, "invalid_grant").should be_false
    # A malformed request, or a refusal that names no code, is not a dead grant.
    ChatGPTAuth.should_reauthenticate_after_refresh?(400, "invalid_request").should be_false
    ChatGPTAuth.should_reauthenticate_after_refresh?(401, nil).should be_false
  end

  it "describes a refresh failure the way the endpoint stated it" do
    error = ChatGPTAuth::OAuthErrorResponse.new(
      error: "temporarily_unavailable",
      error_description: "please retry",
    )

    ChatGPTAuth.format_refresh_error(502, error, "").should eq(
      "ChatGPT token refresh failed: 502 Bad Gateway temporarily_unavailable (please retry)",
    )
  end

  it "keeps the cached refresh token when a refresh omits one" do
    record = ChatGPTAuth.build_auth_record(
      ChatGPTAuth::OAuthTokenResponse.new(access_token: "access-token"),
      "cached-refresh-token",
    )

    record.refresh_token.should eq("cached-refresh-token")
  end
end
