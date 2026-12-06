require "../../../spec_helper"

# The OAuth vocabulary both native authenticators share (upstream
# `providers/internal/auth.rs` and `auth/device.rs`, #2667). One device-code
# prompt, one auth failure and one expiry rule serve ChatGPT and Copilot; the
# browser-WASM fork upstream deleted has no Crystal counterpart, because a
# `Proc` carries no thread-safety bound.
private alias SharedAuth = Crig::Providers::Internal::Auth
private alias SharedDevice = Crig::Providers::Internal::Auth::Device
private alias GptOAuth = Crig::Providers::ChatGPT::OAuth
private alias CopilotOAuth = Crig::Providers::Copilot::OAuth

# A cached record as both providers keep one: every field optional.
private struct SharedAuthRecord
  include JSON::Serializable

  getter token : String?

  def initialize(@token : String? = nil)
  end
end

describe "the shared auth vocabulary" do
  it "is the one prompt and failure both providers report" do
    gpt = GptOAuth::DeviceCodePrompt.new("https://example.invalid/device", "AB-12")
    copilot = CopilotOAuth::DeviceCodePrompt.new("https://example.invalid/device", "AB-12")
    gpt.should eq(copilot)

    error = CopilotOAuth::AuthError.new("device authorization was denied")
    error.should be_a(SharedAuth::AuthError)
    error.message.should eq("device authorization was denied")
  end

  it "invokes a registered handler and renders whether one is registered" do
    seen = [] of SharedAuth::DeviceCodePrompt
    handler = SharedAuth::DeviceCodeHandler.new { |prompt| seen << prompt }
    handler.present?.should be_true
    handler.inspect.should eq("DeviceCodeHandler(<callback>)")
    handler.call(SharedAuth::DeviceCodePrompt.new("https://example.invalid", "XY-9"))
    seen.map(&.user_code).should eq(["XY-9"])

    SharedAuth::DeviceCodeHandler.new.inspect.should eq("DeviceCodeHandler(None)")
  end

  it "expires a token at its stated second, or before it by the caller's skew" do
    now = Time.utc.to_unix
    # No expiry is expired.
    SharedDevice.token_expired?(nil, 0).should be_true
    SharedDevice.token_expired?(now + 120, 0).should be_false
    SharedDevice.token_expired?(now + 30, 60).should be_true
    SharedDevice.token_expired?(now - 1, 0).should be_true
  end

  it "reads and writes a cached record, or its default when there is none" do
    dir = File.tempname("crig", "auth")
    path = File.join(dir, "record.json")
    begin
      # A missing file reads the record type's default.
      SharedDevice.read_json_record(path, SharedAuthRecord).should eq(SharedAuthRecord.new)

      SharedDevice.write_json_record(path, SharedAuthRecord.new("session-token"))
      File.read(path).should contain("session-token")
      SharedDevice.read_json_record(path, SharedAuthRecord).should eq(SharedAuthRecord.new("session-token"))
    ensure
      File.delete?(path)
      Dir.delete?(dir)
    end
  end
end

describe "the native authenticators' records" do
  it "accepts a numeric or string device-code interval" do
    {"5", %q("5")}.each do |interval|
      response = GptOAuth::DeviceCodeResponse.from_json(<<-JSON)
        {"device_auth_id": "deviceauth_123", "user_code": "ABCD-EFGH", "interval": #{interval}}
        JSON
      response.interval.should eq(5)
    end
  end

  it "refuses an API key exchange that states no token" do
    error = expect_raises(CopilotOAuth::AuthError) do
      CopilotOAuth::Authenticator.exchange_api_key(%({"token": "  "}))
    end
    error.message.to_s.should contain("did not include a token")

    CopilotOAuth::Authenticator.exchange_api_key(%({"token": "session-token"}))
      .token.should eq("session-token")
  end
end
