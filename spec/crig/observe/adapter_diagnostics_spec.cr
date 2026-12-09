require "../../spec_helper"

# The diagnostics an observed send may keep (upstream `observe/adapter/scrub.rs`,
# #2502): a request's credentials become secrets its diagnostics are scrubbed
# against, and a reply contributes only a fixed set of names, each value
# scrubbed.
describe "an adapter's diagnostics" do
  it "harvests a request's credential headers and URI, raw and decoded" do
    request = HTTP::Request.new(
      "POST",
      "https://observe.invalid/v1/things/42?key=query-secret&access_token=token-secret",
    )
    request.headers["Authorization"] = "Bearer header-secret"
    request.headers["x-api-key"] = "api-key-secret"
    request.headers["api-key"] = "plain-key-secret"
    request.headers["x-goog-api-key"] = "google-key-secret"

    secrets = Crig::Observe.request_secrets(request)
    # Each credential header's whole value and its token after the scheme.
    ["header-secret", "Bearer header-secret", "api-key-secret", "plain-key-secret",
     "google-key-secret", "query-secret", "token-secret"].each do |secret|
      secrets.should contain(secret)
    end
    # A value that is empty is no secret.
    request.headers["x-api-key"] = ""
    Crig::Observe.request_secrets(request).should_not contain("")
  end

  it "harvests an origin-form request target's query secrets" do
    # A request target has a query but no absolute URL; its credentials count
    # all the same.
    request = HTTP::Request.new("POST", "/v1/things/42?api_key=origin-secret")

    Crig::Observe.request_secrets(request).should contain("origin-secret")
  end

  it "keeps only the allowlisted reply headers, each value scrubbed" do
    secret = "synthetic-credential-12345"
    headers = HTTP::Headers{
      "retry-after"              => "2",
      "x-request-id"             => secret,
      "x-ratelimit-reset-tokens" => "x" * 4096,
      "set-cookie"               => secret,
      "authorization"            => secret,
      "x-private-detail"         => secret,
    }

    kept = Crig::Observe.scrubbed_headers(headers, [secret])
    kept.should eq({
      "retry-after"              => "2",
      "x-request-id"             => "[redacted]",
      "x-ratelimit-reset-tokens" => "[truncated]",
    })
    # A cookie, an authentication header and an arbitrary `x-*` header are never
    # persisted, under any name.
    kept.keys.should_not contain("set-cookie")
    kept.keys.should_not contain("authorization")
    kept.keys.should_not contain("x-private-detail")
  end

  it "keeps an empty map for a reply with no allowlisted header" do
    Crig::Observe.scrubbed_headers(
      HTTP::Headers{"content-type" => "application/json"},
      [] of String,
    ).should be_empty
  end
end
