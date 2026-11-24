require "../../../spec_helper"

# Ported from `providers/registry/tests.rs`'s
# `a_configured_base_url_round_trips_through_serialization` and from
# `tests/provider_config_base_url_env.rs` (upstream #2700): a configuration
# reports the host it sends to, can be pointed at another one with every other
# setting kept, and a configuration read from the environment reports the base
# URL its dialect's override variable names, normalized as the family's own
# builder normalizes it.
private def registry_base_url_with_env(vars : Hash(String, String?), &) : Nil
  previous = {} of String => String?
  vars.each_key { |name| previous[name] = ENV[name]? }
  vars.each do |name, value|
    if value
      ENV[name] = value
    else
      ENV.delete(name)
    end
  end
  begin
    yield
  ensure
    previous.each do |name, value|
      if value
        ENV[name] = value
      else
        ENV.delete(name)
      end
    end
  end
end

module Crig::Providers::Registry
  describe ProviderConfig do
    it "round-trips a configured base URL through serialization" do
      host = "https://gateway.invalid/v2"

      {"openai/openai", "anthropic/anthropic", "gcp.gemini/gemini"}.each do |selection|
        config = ProviderId.resolve(selection).config("sk-secret").not_nil!.with_base_url(host)

        json = config.to_json
        json.should contain(host)

        read = ProviderConfig.from_json(json)
        read.base_url.should eq(host)
        read.should eq(config.with_credential(""))
      end
    end

    it "reports the base URL an environment override names" do
      registry_base_url_with_env(
        {
          "OPENAI_API_KEY"     => "sk-test",
          "OPENAI_BASE_URL"    => "http://127.0.0.1:9/openai/v1",
          "ANTHROPIC_API_KEY"  => "sk-test",
          "ANTHROPIC_BASE_URL" => "http://127.0.0.1:9/anthropic/v1/",
          "GEMINI_API_KEY"     => "test",
        },
      ) do
        openai = ProviderConfig.open_ai(Crig::Providers::OpenAI::OpenAIConfig.from_env)
        openai.base_url.should eq("http://127.0.0.1:9/openai/v1")

        # A Messages-format configuration normalizes the URL as its builder does.
        anthropic = ProviderConfig.anthropic(Crig::Providers::Anthropic::AnthropicConfig.from_env)
        anthropic.base_url.should eq("http://127.0.0.1:9/anthropic")

        # Gemini names no override variable, so it keeps its public host.
        gemini = ProviderConfig.gemini(Crig::Providers::Gemini::GeminiConfig.from_env)
        gemini.base_url.should eq(Crig::Providers::Gemini::GEMINI_API_BASE_URL)
      end
    end
  end
end
