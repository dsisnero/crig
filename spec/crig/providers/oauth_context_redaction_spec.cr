require "../../spec_helper"

# Local diagnostic policy, independent of provider responses or cassettes
# (ported from `wire/secret/tests.rs`'s
# `chatgpt_auth_context_debug_redacts_retained_credential` and
# `copilot_auth_context_debug_redacts_retained_credential`, upstream #2546):
# the credential a provider's authenticator resolved never renders. The port
# wraps it in `Wire::Secret`, so every rendering of the context — and of the
# field itself — is the sentinel, while `expose` still hands the token to the
# request that needs it.
describe "provider auth context redaction (upstream #2546)" do
  it "keeps a retained ChatGPT token out of every rendering" do
    key = "synthetic-chatgpt-context-token"
    context = Crig::Providers::ChatGPT::OAuth::AuthContext.new("synthetic-chatgpt-context-token", "synthetic-account")

    context.access_token.expose.should eq(key)
    context.account_id.should eq("synthetic-account")
    context.inspect.should contain("[redacted]")
    context.inspect.should_not contain(key)
    context.to_s.should_not contain(key)
  end

  it "keeps a retained Copilot token out of every rendering" do
    key = "synthetic-copilot-context-key"
    context = Crig::Providers::Copilot::OAuth::AuthContext.new("synthetic-copilot-context-key")

    context.access_token.expose.should eq(key)
    context.inspect.should contain("[redacted]")
    context.inspect.should_not contain(key)
    context.to_s.should_not contain(key)
  end
end
