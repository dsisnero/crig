require "../../spec_helper"

# Ported from `providers/registry/tests.rs` (upstream #2419, #2538): a
# credential-free, self-describing provider reference — `vendor[/format]:model`
# — over this build's dialect tables, with an explicit configuration as the
# other way to name a provider. The cells here cover the portable half:
# identity, resolution, spelling and serialization. A reference resolved *to a
# live model* (`completion_model`, `completion_handler`) waits on the dyn-model
# and serve layers and is registered in `plans/v43.md` Phase 12.
module Crig::Providers::Registry
  describe Format do
    it "names the three protocol families" do
      Format::OpenAi.as_str.should eq("openai")
      Format::Anthropic.as_str.should eq("anthropic")
      Format::Gemini.as_str.should eq("gemini")

      Format.named("anthropic").should eq(Format::Anthropic)
      Format.named("llama").should be_nil
    end

    it "is not the route a provider serves" do
      # A family is the grammar; which endpoint a configuration picks is the
      # route, and both of an OpenAI-shaped provider's endpoints are `openai`.
      openai = ProviderId.resolve("openai")
      openai.format.should eq(Format::OpenAi)
      Crig::Providers::OpenAI::OpenAIConfig.with_key(
        Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "k"
      ).with_route(Crig::Providers::OpenAI::Wire::Route::Responses).responses("m")
      openai.to_s.should eq("openai/openai")
    end

    it "is the tag a stored configuration carries" do
      Format::Gemini.to_json.should eq(%("gemini"))
      Format.from_json(%("openai")).should eq(Format::OpenAi)
      expect_raises(JSON::ParseException) { Format.from_json(%("llama")) }
    end
  end

  describe ProviderId do
    it "registers one selection per dialect in every family" do
      selections = ProviderId.all

      selections.map(&.format).uniq.sort_by(&.as_str).should eq([Format::Anthropic, Format::Gemini, Format::OpenAi])
      # Every OpenAI-shaped dialect, every Messages-format dialect, and Gemini.
      selections.count(&.format.open_ai?).should eq(Crig::Providers::OpenAI::Wire::Dialects.all.size)
      selections.count(&.format.anthropic?).should eq(Crig::Providers::Anthropic::Wire::Dialects.all.size)
      selections.count(&.format.gemini?).should eq(1)
      selections.map(&.vendor).should contain("gcp.gemini")
    end

    it "resolves a bare vendor that only one family claims" do
      selection = ProviderId.resolve("deepseek")

      selection.vendor.should eq("deepseek")
      selection.format.should eq(Format::OpenAi)
    end

    it "resolves a qualified vendor and format" do
      ProviderId.resolve("deepseek/openai").format.should eq(Format::OpenAi)
      ProviderId.resolve("zai/anthropic").format.should eq(Format::Anthropic)
      ProviderId.resolve("gcp.gemini/gemini").format.should eq(Format::Gemini)
    end

    it "refuses an ambiguous bare vendor and names resolvable alternatives" do
      # A vendor in both the OpenAI and Messages tables has no bare spelling.
      error = expect_raises(SelectionError) { ProviderId.resolve("zai") }

      error.kind.ambiguous?.should be_true
      error.vendor.should eq("zai")
      (error.alternatives & ["zai/openai", "zai/anthropic"]).size.should eq(2)
      # Every alternative the error names is one this build accepts.
      error.alternatives.each { |alternative| ProviderId.resolve(alternative).vendor.should eq("zai") }
    end

    it "refuses an unknown vendor, an unknown format and a malformed selection" do
      unknown = expect_raises(SelectionError) { ProviderId.resolve("nonesuch") }
      unknown.kind.unknown?.should be_true
      unknown.vendor.should eq("nonesuch")

      unregistered = expect_raises(SelectionError) { ProviderId.resolve("gcp.gemini/anthropic") }
      unregistered.kind.unregistered?.should be_true
      unregistered.alternatives.should contain("gcp.gemini/gemini")

      expect_raises(SelectionError) { ProviderId.resolve("nonesuch/anthropic") }.kind.unknown?.should be_true

      bad_format = expect_raises(SelectionError) { ProviderId.resolve("deepseek/llama") }
      bad_format.kind.unknown_format?.should be_true
      bad_format.format.should eq("llama")

      expect_raises(SelectionError) { ProviderId.resolve("") }.kind.malformed?.should be_true
      expect_raises(SelectionError) { ProviderId.resolve("/openai") }.kind.malformed?.should be_true
      expect_raises(SelectionError) { ProviderId.resolve("a/b/c") }.kind.malformed?.should be_true
    end

    it "spells itself vendor/format" do
      ProviderId.resolve("deepseek/openai").to_s.should eq("deepseek/openai")
      ProviderId.resolve("gcp.gemini").to_s.should eq("gcp.gemini/gemini")
    end

    it "says which credential it wants, and whether it needs one at all" do
      ProviderId.resolve("deepseek").api_key_env.should eq("DEEPSEEK_API_KEY")
      ProviderId.resolve("gcp.gemini").api_key_env.should eq("GEMINI_API_KEY")

      # A local llama-server authenticates optionally: naming its variable is a
      # hint, not a requirement.
      ProviderId.resolve("llamacpp").requires_credential?.should be_false
      ProviderId.resolve("deepseek").requires_credential?.should be_true
      ProviderId.resolve("gcp.gemini").requires_credential?.should be_true
    end
  end

  describe ProviderRef do
    it "canonicalizes shorthand on write" do
      reference = ProviderRef.parse("deepseek:deepseek-chat")

      reference.model.should eq("deepseek-chat")
      reference.to_s.should eq("deepseek/openai:deepseek-chat")
      reference.id.not_nil!.to_s.should eq("deepseek/openai")
    end

    it "round-trips every registered identity through its qualified spelling" do
      ProviderId.all.each do |selection|
        reference = ProviderRef.parse("#{selection}:some-model")

        reference.id.should eq(selection)
        reference.to_s.should eq("#{selection}:some-model")
      end
    end

    it "keeps the model identifier's own separators" do
      reference = ProviderRef.parse("deepseek:accounts/fireworks/models/x:y")

      reference.model.should eq("accounts/fireworks/models/x:y")
      reference.to_s.should eq("deepseek/openai:accounts/fireworks/models/x:y")
    end

    it "refuses a missing model, an empty model and a selection that does not resolve" do
      expect_raises(RefError) { ProviderRef.parse("deepseek") }.kind.no_model?.should be_true
      expect_raises(RefError) { ProviderRef.parse("deepseek:") }.kind.no_model?.should be_true
      expect_raises(RefError) { ProviderRef.registered(ProviderId.resolve("deepseek"), "") }.kind.empty_model?.should be_true
      expect_raises(RefError) { ProviderRef.parse("nonesuch:m") }.selection.not_nil!.kind.unknown?.should be_true
    end

    it "clears the credential of an explicit configuration" do
      config = Crig::Providers::OpenAI::OpenAIConfig.with_key(
        Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "sk-secret"
      )
      reference = ProviderRef.configured(ProviderConfig.open_ai(config), "gpt-4o")

      reference.to_s.should eq("openai/openai:gpt-4o")
      reference.provider.kind.configured?.should be_true
      # References are persistent recipes: a credential supplied for one call
      # is not part of them.
      config.api_key.empty?.should be_false
      reference.config("sk-other").unauthenticated?.should be_false
      reference.config("").unauthenticated?.should be_true
    end

    it "writes a registered reference as a string and a configured one as an object" do
      registered = ProviderRef.parse("deepseek:chat")
      configured = ProviderRef.configured(
        ProviderConfig.open_ai(
          Crig::Providers::OpenAI::OpenAIConfig.with_key(
            Crig::Providers::OpenAI::Wire::Dialects::OPENAI, ""
          )
        ),
        "gpt-4o",
      )

      registered.to_json.should eq(%("deepseek/openai:chat"))
      JSON.parse(configured.to_json).as_h.has_key?("config").should be_true
      JSON.parse(configured.to_json).as_h.has_key?("model").should be_true
    end

    it "reads both forms back, and describes equivalent ones alike" do
      registered = ProviderRef.from_json(%("deepseek/openai:chat"))
      registered.to_s.should eq("deepseek/openai:chat")

      config = ProviderConfig.open_ai(
        Crig::Providers::OpenAI::OpenAIConfig.with_key(
          Crig::Providers::OpenAI::Wire::Dialects::DEEPSEEK, "sk-key"
        )
      )
      configured = ProviderRef.configured(config, "deepseek-chat")

      # A configuration keeps its host and options through the object form,
      # and spells the same label a registered reference would.
      rebuilt = ProviderRef.from_json(configured.to_json)
      rebuilt.to_s.should eq(ProviderRef.parse("deepseek:deepseek-chat").to_s)
      rebuilt.id.should eq(ProviderId.resolve("deepseek"))
      rebuilt.provider.kind.configured?.should be_true
    end

    it "round-trips configurations that differ only in host, and mints no preset for a custom dialect" do
      local = ProviderConfig.open_ai(
        Crig::Providers::OpenAI::OpenAIConfig.with_key(
          Crig::Providers::OpenAI::Wire::Dialects::OPENAI, ""
        ).with_base_url("http://localhost:8080/v1")
      )
      hosted = ProviderConfig.open_ai(
        Crig::Providers::OpenAI::OpenAIConfig.with_key(
          Crig::Providers::OpenAI::Wire::Dialects::OPENAI, ""
        )
      )

      ProviderConfig.from_json_value(local.to_json_value).to_json.should eq(local.to_json)
      local.to_json.should_not eq(hosted.to_json)

      # A custom dialect is a configuration this build can carry, but a
      # reference to it names no catalog preset.
      custom = Crig::Providers::Anthropic::Wire::Dialect.new(
        name: "acme-anthropic",
        base_url: "https://acme.invalid",
        api_key_env: "ACME_KEY",
      )
      reference = ProviderRef.configured(
        ProviderConfig.anthropic(
          Crig::Providers::Anthropic::AnthropicConfig.with_dialect("k", custom)
        ),
        "m",
      )

      reference.id.should be_nil
      reference.to_s.should eq("acme-anthropic/anthropic:m")
    end

    it "refuses malformed structured input and keeps configuration errors" do
      expect_raises(Exception) { ProviderRef.from_json(%({"model":"m"})) }
      expect_raises(Exception) { ProviderRef.from_json(%({"config":{"openai":{"bogus":1}},"model":"m"})) }
      expect_raises(Exception) { ProviderRef.from_json(%({"config":{"llama":{}},"model":"m"})) }
      expect_raises(Exception) { ProviderRef.from_json(%({"config":{"openai":{}},"model":""})) }
    end
  end
end
