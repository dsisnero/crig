require "../../../spec_helper"

# Ported from `providers/azure/extension/tests.rs` (upstream v0.44 #2750): Azure's
# Chat options (OpenAI's Chat fields plus its own data sources) as the body the
# wire encodes, its reserved-leaf walk, its field-setter law, and its extras read
# from Copilot's recorded reply — which carries the same content-filter fields and
# is the recording upstream reads here too.
#
# One upstream cell stays `missing` in **Phase 5**: it reads its extras off a
# response's `ReplyExtras` door, and the read is pinned here meanwhile.

private alias AzureOptions = Crig::Providers::Azure::AzureOptions
private alias AzureExtras = Crig::Providers::Azure::AzureExtras
private alias AzureExtension = Crig::Providers::Azure::Extension
private alias OpenAI = Crig::Providers::OpenAI
private alias Azure = Crig::Providers::Azure

private def azure_chat(api_version : String = "2025-04-01-preview")
  OpenAI::OpenAIConfig.with_key(OpenAI::Wire::Dialects::AZURE, "key")
    .with_base_url("https://example.openai.azure.com")
    .with_api_version(api_version)
    .chat(Azure::GPT_4O_MINI)
end

private def azure_body(options : AzureOptions, api_version : String = "2025-04-01-preview")
  extension_body(azure_chat(api_version), options)
end

describe "Azure OpenAI's provider extension" do
  it "names its provider, its options and its extras" do
    AzureExtension::PROVIDER.should eq("azure.openai")
    Crig::Providers::Registry::ProviderId.catalog(AzureExtension::PROVIDER).should_not be_nil
    AzureExtension::Options.new.provider.should eq(AzureExtension::PROVIDER)
    azure_chat.describe.api.should eq("openai.chat")
  end

  it "lands data sources at the top level" do
    source = JSON.parse(
      %({"type": "azure_search", "parameters": {"endpoint": "https://search.example", "index_name": "docs"}}),
    )
    azure_body(AzureOptions.new.data_source(source))["data_sources"].not_nil!.to_json.should eq(
      %([{"type":"azure_search","parameters":{"endpoint":"https://search.example","index_name":"docs"}}]),
    )
  end

  # OpenAI's Chat fields, reused rather than restated, land here too.
  it "lands OpenAI's Chat fields on Azure" do
    options = AzureOptions.new.chat(OpenAI::ChatOptions.new.logprobs(true).top_logprobs(2))
    body = azure_body(options)
    body["logprobs"].not_nil!.as_bool.should be_true
    body["top_logprobs"].not_nil!.as_i.should eq(2)
  end

  # Every option set at once writes no leaf a mapped option, the request or the
  # wire owns.
  it "writes no leaf the request or a mapped option owns" do
    options = AzureOptions.new
      .chat(OpenAI::ChatOptions.new.logit_bias(1, 1).presence_penalty(0.2))
      .data_source(JSON.parse(%({"type": "azure_search"})))
    extension_assert_no_reserved_leaf([azure_chat("2024-10-21"), azure_chat("2025-04-01-preview")], options)
  end

  # Copilot's recording carries the content-filter fields Azure returns.
  it "reads a content-filtered reply's extras" do
    raw = JSON.parse(extension_recorded_reply("copilot/agent/completion_smoke"))
    extras = AzureExtras.from_reply("openai.chat", raw)

    filters = extras.prompt_filter_results.not_nil!
    filters.first.as_h.not_nil!["prompt_index"].as_i.should eq(0)
    extras.content_filter_results.not_nil!.as_h.not_nil!["hate"].as_h.not_nil!["filtered"]
      .as_bool.should be_false
    extras.service_tier.should eq("default")
    extras.completion_tokens_details.not_nil!.rejected_prediction_tokens.should eq(0)
    extras.prompt_tokens_details.not_nil!.cached_tokens.should_not be_nil

    # A sparse reply reads nil throughout, and a field of the wrong shape is an
    # error.
    sparse = AzureExtras.from_reply("openai.chat", JSON.parse("{}"))
    sparse.service_tier.should be_nil
    sparse.prompt_filter_results.should be_nil
    expect_raises(JSON::ParseException) do
      AzureExtras.from_reply("openai.chat", JSON.parse(%({"service_tier": 3})))
    end
  end

  # Each Chat field setter equals the `chat` form, as a value and as the section
  # it writes.
  it "makes each field setter equal the section form" do
    chat = ->(section : OpenAI::ChatOptions) { AzureOptions.new.chat(section) }
    pairs = [
      {AzureOptions.new.logprobs(true), chat.call(OpenAI::ChatOptions.new.logprobs(true))},
      {AzureOptions.new.top_logprobs(3), chat.call(OpenAI::ChatOptions.new.top_logprobs(3))},
      {AzureOptions.new.frequency_penalty(0.5), chat.call(OpenAI::ChatOptions.new.frequency_penalty(0.5))},
      {AzureOptions.new.presence_penalty(0.25), chat.call(OpenAI::ChatOptions.new.presence_penalty(0.25))},
      {AzureOptions.new.logit_bias(42, -100), chat.call(OpenAI::ChatOptions.new.logit_bias(42, -100))},
      {AzureOptions.new.prediction("draft"), chat.call(OpenAI::ChatOptions.new.prediction("draft"))},
      {
        AzureOptions.new.data_source(JSON.parse(%({"type": "azure_search"}))).logprobs(true).top_logprobs(2),
        AzureOptions.new.data_source(JSON.parse(%({"type": "azure_search"})))
          .chat(OpenAI::ChatOptions.new.logprobs(true).top_logprobs(2)),
      },
    ]
    pairs.each do |(short, long)|
      short.sections.should eq(long.sections)
      short.sections["openai.chat"].as_h.not_nil!.empty?.should be_false
    end
  end
end
