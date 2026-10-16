require "../../../spec_helper"

# Ported from `operation/completion/tests.rs`
# `a_gateway_attributes_reasoning_to_the_upstream_family` and the issuer
# expectations of `openrouter_replays_only_the_requested_familys_reasoning`
# (upstream #2580).
describe "OpenAI-family reasoning issuers (v0.43)" do
  describe ".upstream_reasoning_issuer" do
    it "attributes Claude to Anthropic, whatever the gateway surface" do
      Crig::Providers::OpenAI::Wire.upstream_reasoning_issuer(
        "openrouter", "anthropic/claude-haiku-4.5"
      ).should eq("anthropic")
      Crig::Providers::OpenAI::Wire.upstream_reasoning_issuer(
        "openrouter", "~anthropic/claude-sonnet"
      ).should eq("anthropic")
    end

    it "scopes every other family to the gateway and vendor" do
      Crig::Providers::OpenAI::Wire.upstream_reasoning_issuer(
        "openrouter", "openai/gpt-5-mini"
      ).should eq("openrouter/openai")
      Crig::Providers::OpenAI::Wire.upstream_reasoning_issuer(
        "openrouter", "google/gemini-3-flash-preview"
      ).should eq("openrouter/google")
      Crig::Providers::OpenAI::Wire.upstream_reasoning_issuer(
        "openrouter", "openrouter/auto"
      ).should eq("openrouter/openrouter")
    end
  end

  describe ".replay_reasoning_issuers" do
    it "replays only its own reasoning when the gateway does not scope upstream" do
      Crig::Providers::OpenAI::Wire.replay_reasoning_issuers(
        "deepseek", "deepseek-v4-flash", upstream: false
      ).should eq(["deepseek"])
    end

    it "replays the requested family and the gateway alone" do
      Crig::Providers::OpenAI::Wire.replay_reasoning_issuers(
        "openrouter", "google/gemini-3-flash-preview", upstream: true
      ).should eq(["openrouter/google", "openrouter"])
      Crig::Providers::OpenAI::Wire.replay_reasoning_issuers(
        "openrouter", "anthropic/claude-haiku-4.5", upstream: true
      ).should eq(["anthropic", "openrouter"])
    end

    it "replays every relayed family for a router or preset" do
      ["openrouter/auto", "@preset/fast"].each do |model|
        Crig::Providers::OpenAI::Wire.replay_reasoning_issuers(
          "openrouter", model, upstream: true
        ).should eq(["anthropic", "openrouter/", "openrouter"])
      end
    end
  end
end
