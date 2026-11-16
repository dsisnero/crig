require "../../../spec_helper"

# The Responses `service_tier` a request may name (upstream
# `openai/responses_api/tests.rs`'s `service_tier_serializes_expected_strings`):
# the five tiers the API documents travel as their own lowercase strings, and a
# provider-specific tier travels verbatim rather than being dropped.
describe Crig::Providers::OpenAI::OpenAIServiceTier do
  it "serializes each documented tier as its own string" do
    Crig::Providers::OpenAI::OpenAIServiceTier::Auto.to_wire.should eq("auto")
    Crig::Providers::OpenAI::OpenAIServiceTier::Default.to_wire.should eq("default")
    Crig::Providers::OpenAI::OpenAIServiceTier::Flex.to_wire.should eq("flex")
    Crig::Providers::OpenAI::OpenAIServiceTier::Priority.to_wire.should eq("priority")
    Crig::Providers::OpenAI::OpenAIServiceTier::Standard.to_wire.should eq("standard")
  end

  it "serializes a provider-specific tier verbatim" do
    tier = Crig::Providers::OpenAI::OpenAIServiceTier.new(
      Crig::Providers::OpenAI::OpenAIServiceTier::Kind::Other,
      "provider_experimental",
    )

    tier.to_wire.should eq("provider_experimental")
    Crig::Providers::OpenAI::OpenAIServiceTier.from_wire("provider_experimental").to_wire.should eq(
      "provider_experimental",
    )
  end
end
