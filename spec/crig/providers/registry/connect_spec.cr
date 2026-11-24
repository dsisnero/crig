require "../../../spec_helper"

# Ported from `providers/registry/tests.rs` (upstream v0.44.0):
# `connect_selects_by_spec_or_reference`, `connect_takes_every_selector_spelling`,
# `ids_of_different_vendors_differ_in_one_format`,
# `registered_references_of_different_vendors_differ` and
# `a_repeated_reference_field_is_refused`. A selector is a catalog entry or a
# reference in either grammar, and a provider only the catalog knows is named
# with the companion crate that serves it rather than connected.
private alias ConnectSelector = Crig::Providers::Registry::ModelSelector
private alias ConnectError = Crig::Providers::Registry::ConnectError
private alias ConnectCatalog = Crig::Catalog::Catalog

private def connect_spec_http : HttpTransportSpecClient
  json = (%({"id":"cmpl-1","model":"gpt-5.5","choices":[],) +
          %("usage":{"prompt_tokens":1,"completion_tokens":1,"total_tokens":2}}))
  HttpTransportSpecClient.new(json.to_slice)
end

module Crig::Providers::Registry
  describe ModelSelector do
    it "selects the model a spec or a reference names" do
      label = ->(selector : ModelSelector) { selector.provider_ref.to_s }

      label.call(ModelSelector.reference("anthropic/claude-opus-5-5"))
        .should eq("anthropic/anthropic:claude-opus-5-5")
      label.call(ModelSelector.reference("openrouter/anthropic/claude-sonnet-4.5"))
        .should eq("openrouter/openai:anthropic/claude-sonnet-4.5")
      # A `:` inside the model id stays in the model. Upstream spells this case
      # with `ollama`, which this build registers in Phase 11; `llamacpp` is the
      # same OpenAI-shaped local selection.
      label.call(ModelSelector.reference("llamacpp/qwen3:4b"))
        .should eq("llamacpp/openai:qwen3:4b")
      # The selection grammar picks the format when a vendor serves two.
      label.call(ModelSelector.reference("zai/anthropic:glm-5")).should eq("zai/anthropic:glm-5")
      # `vendor/model` takes the vendor's first registered selection.
      label.call(ModelSelector.reference("zai/glm-5")).should eq("zai/openai:glm-5")

      spec = ConnectCatalog.builtin.resolve("openai/gpt-5.5").not_nil!
      label.call(ModelSelector.spec(spec)).should eq("openai/openai:gpt-5.5")

      bedrock = ConnectCatalog.builtin.resolve("aws_bedrock/us.anthropic.claude-sonnet-5").not_nil!
      [
        ModelSelector.spec(bedrock),
        ModelSelector.reference("aws_bedrock/us.anthropic.claude-sonnet-5"),
      ].each do |selector|
        error = expect_raises(ConnectError) { selector.provider_ref }
        error.kind.catalog_only?.should be_true
        (error.message || "").should contain("rig-bedrock")
      end

      expect_raises(ConnectError) { ModelSelector.reference("no-model").provider_ref }
        .kind.malformed?.should be_true

      unknown = expect_raises(ConnectError) { ModelSelector.reference("nosuchvendor/model").provider_ref }
      unknown.kind.reference?.should be_true
      unknown.error.not_nil!.selection.not_nil!.kind.unknown?.should be_true

      # A reference never names a catalog-only provider.
      expect_raises(RefError) { ProviderRef.registered(bedrock.provider, "m") }

      model = Registry.connect(
        ModelSelector.reference("openai/gpt-5.5"), "sk-test", connect_spec_http,
      )
      model.id.should eq("gpt-5.5")
    end

    it "takes a spec, a reference string or a selector" do
      spec = ConnectCatalog.builtin.resolve("openai/gpt-5.5").not_nil!

      Registry.connect(spec, "sk-test", connect_spec_http).id.should eq("gpt-5.5")
      Registry.connect("openai/gpt-5.5", "sk-test", connect_spec_http).id.should eq("gpt-5.5")
      Registry.connect(
        Crig::Completion::ModelRef.new("openai/gpt-5.5"), "sk-test", connect_spec_http,
      ).id.should eq("gpt-5.5")
      Registry.connect(
        ModelSelector.reference("openai/gpt-5.5"), "sk-test", connect_spec_http,
      ).id.should eq("gpt-5.5")

      error = expect_raises(ConnectError) do
        Registry.connect("candle/qwen3", "", connect_spec_http)
      end
      error.kind.catalog_only?.should be_true
      error.vendor.should eq("candle")
      error.served_by.should eq("the `rig-candle` crate")

      expect_raises(ConnectError) { Registry.connect("no-model", "", connect_spec_http) }
        .kind.malformed?.should be_true
    end
  end

  describe ProviderId do
    it "keeps two vendors' ids apart in one format" do
      openai = ProviderId.resolve("openai/openai")
      venice = ProviderId.resolve("venice/openai")

      openai.format.should eq(venice.format)
      openai.should_not eq(venice)
    end
  end

  describe ProviderRef do
    it "keeps two vendors' references apart" do
      openai = ProviderRef.parse("openai/openai:gpt-5.5")
      venice = ProviderRef.parse("venice/openai:gpt-5.5")

      openai.should_not eq(venice)
      openai.should eq(ProviderRef.parse("openai/openai:gpt-5.5"))
    end

    it "refuses a repeated field in the object form" do
      config = ProviderId.resolve("openai/openai").config("").not_nil!
      object = config.to_json

      {
        "config" => %({"config":#{object},"config":#{object},"model":"gpt-5.5"}),
        "model"  => %({"config":#{object},"model":"gpt-5.5","model":"gpt-5.5"}),
      }.each do |field, text|
        error = expect_raises(JSON::ParseException) { ProviderRef.from_json(text) }
        (error.message || "").should contain("duplicate field `#{field}`")
      end
    end
  end
end
