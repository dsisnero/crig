require "../spec_helper"

# Host-facing diagnostics scrubbing: a URL's credentials are secrets, and a
# message carrying one (or a sensitive marker) is redacted whole, or truncated
# when too long (upstream #2502).
describe Crig::Observe do
  it "extracts a URL's credentials as secrets" do
    secrets = Crig::Observe.diagnostic_url_secrets(
      "https://user:hunter2@example.invalid/v1?key=abc123&search=fine")

    secrets.should contain("hunter2")
    secrets.should contain("abc123")
    secrets.should_not contain("fine")
  end

  it "redacts a diagnostic carrying a secret and leaves a plain one" do
    secrets = Crig::Observe.diagnostic_url_secrets(
      "https://user:hunter2@example.invalid/v1?key=abc123&search=fine")

    scrubbed = Crig::Observe.scrub_diagnostic("request to key=abc123 failed", secrets)
    scrubbed.should_not contain("abc123")
    Crig::Observe.scrub_diagnostic("plain failure", secrets).should eq("plain failure")
  end

  it "truncates an over-long diagnostic and redacts sensitive markers" do
    Crig::Observe.scrub_diagnostic("x" * 600, [] of String).should eq("[truncated]")
    Crig::Observe.scrub_diagnostic("Authorization: Bearer abc", [] of String).should eq("[redacted]")
    Crig::Observe.scrub_diagnostic("sk-live-secret", [] of String).should eq("[redacted]")
  end

  it "matches a percent-encoded secret in a diagnostic" do
    secrets = Crig::Observe.diagnostic_url_secrets("https://example.invalid/v1?key=a%2Fb")
    secrets.should contain("a/b")

    scrubbed = Crig::Observe.scrub_diagnostic("encoded a%2Fb here", secrets)
    scrubbed.should eq("[redacted]")
  end
end
