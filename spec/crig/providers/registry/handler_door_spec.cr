require "../../../spec_helper"

# The registry's handler door, and what a stored configuration carries into the
# request it encodes (ported from `providers/registry/tests.rs`, upstream #2419,
# #2538): a configuration becomes a *handler* a host can register, both doors of
# a dual-format vendor keep their own endpoint, and the options a stored document
# names reach the body and the headers.
private alias Registry = Crig::Providers::Registry

private def door_client : HttpTransportSpecClient
  HttpTransportSpecClient.new(body: Bytes.empty)
end

# The body the Responses endpoint would send for a preamble request.
private def door_responses_body(config : Registry::ProviderConfig) : JSON::Any
  provider = config.openai
  raise "an OpenAI configuration" unless provider

  encoded = provider.responses("gpt-4.1-mini").encode(
    Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("hello")],
      preamble: "be brief",
    ),
    Crig::Wire::Mode::Unary,
  )
  bytes = encoded.body.bytes
  raise "the Responses endpoint sends a serialized body" unless bytes

  JSON.parse(String.new(bytes))
end

describe "a configuration's handler door" do
  # A gateway the old vocabulary could not name is expressible as a configuration
  # and builds a handler.
  it "materializes a gateway the catalog cannot name" do
    json = %({"config":{"openai":{"api_key":"[redacted]",) +
           %("base_url":"https://api.venice.ai/api/v1","dialect":"venice",) +
           %("auth":"Bearer"}},"model":"venice-uncensored"})
    reference = Registry::ProviderRef.from_json(json)

    reference.to_s.should eq("venice/openai:venice-uncensored")
    config = reference.config("vk-test")
    config.unauthenticated?.should be_false

    handler = config.completion_handler("default", reference.model, door_client)
    descriptor = handler.descriptor
    # The label reaches the descriptor, and the family is the model's.
    descriptor.key.as_str.should eq("model:default")
    descriptor.family.model_ref.try(&.as_str).should eq("default")
    descriptor.family.kind.completion?.should be_true
  end

  # The registered and configured paths that mean the same thing build the same
  # handler descriptor.
  it "describes a registered and an equivalent configured reference alike" do
    registered = Registry::ProviderRef.parse("deepseek:deepseek-chat")
    configured = Registry::ProviderRef.configured(
      Registry::ProviderId.resolve("deepseek/openai").config("").not_nil!,
      "deepseek-chat",
    )

    registered.id.should eq(configured.id)
    from_reference = registered.config("k")
      .completion_handler("default", registered.model, door_client).descriptor
    from_config = configured.config("k")
      .completion_handler("default", configured.model, door_client).descriptor

    from_reference.to_json.should eq(from_config.to_json)
  end

  # Both doors of a dual-format vendor resolve to the configuration and host
  # their dialect documents — no credential, no network.
  it "reaches both doors of a dual-format vendor's own endpoint" do
    chat = Registry::ProviderId.resolve("zai/openai")
    messages = Registry::ProviderId.resolve("zai/anthropic")

    chat.vendor.should eq(messages.vendor)
    chat.format.should_not eq(messages.format)

    openai = chat.config("").not_nil!.openai
    raise "zai/openai is an OpenAI configuration" unless openai
    openai.base_url.should eq("https://api.z.ai/api/paas/v4")
    openai.dialect.name.should eq("zai")

    anthropic = messages.config("").not_nil!.anthropic
    raise "zai/anthropic is a Messages configuration" unless anthropic
    anthropic.base_url.should eq("https://api.z.ai/api/anthropic")
    anthropic.dialect.name.should eq("zai")
    chat.api_key_env.should eq(messages.api_key_env)
  end

  # The instruction placement a configuration carries reaches the encoded request
  # body, in both directions.
  it "reaches the request body with the configured instruction placement" do
    openai = Registry::ProviderId.resolve("openai/openai")

    # Absent: the dialect's own placement — top-level `instructions`.
    default = door_responses_body(openai.config("k").not_nil!)
    default["instructions"]?.try(&.as_s?).should eq("be brief")

    # Overridden in data: the preamble travels as a `system` message in `input`
    # and no top-level `instructions` is sent.
    json = %({"config":{"openai":{"api_key":"[redacted]",) +
           %("base_url":"https://api.openai.com/v1","dialect":"openai",) +
           %("auth":"Bearer","system_instructions":"input_system_messages"}},) +
           %("model":"gpt-4.1-mini"})
    reference = Registry::ProviderRef.from_json(json)
    provider = reference.config("k").openai
    raise "an OpenAI configuration" unless provider
    provider.system_instructions_placement.should eq(
      Crig::Providers::OpenAI::SystemInstructionsPlacement::InputSystemMessages,
    )

    overridden = door_responses_body(reference.config("k"))
    overridden["instructions"]?.should be_nil
    input = overridden["input"]?.try(&.as_a?)
    raise "an input array" unless input
    input.any? do |item|
      item["role"]?.try(&.as_s?) == "system" && item.to_json.includes?("be brief")
    end.should be_true
  end

  # The Anthropic version and beta options a configuration carries reach the
  # request headers.
  it "reaches the request headers with the configured version and betas" do
    json = %({"config":{"anthropic":{"api_key":"[redacted]",) +
           %("base_url":"https://api.anthropic.com","version":"2023-01-01",) +
           %("betas":["beta-one","beta-two"],"dialect":"anthropic"}},) +
           %("model":"claude-haiku-4-5"})
    reference = Registry::ProviderRef.from_json(json)
    provider = reference.config("sk-test").anthropic
    raise "a Messages configuration" unless provider

    encoded = provider.completion(reference.model).encode(
      Crig::Completion::Request::CompletionRequest.new(
        chat_history: [Crig::Completion::Message.user("hello")],
      ),
      Crig::Wire::Mode::Unary,
    )
    headers = encoded.request.headers
    headers["anthropic-version"]?.should eq("2023-01-01")
    headers["anthropic-beta"]?.should eq("beta-one,beta-two")
    headers["x-api-key"]?.should eq("sk-test")
  end

  # A configured Copilot host stays explicit when the credential changes: the
  # reference keeps the host its token chose, and the host does not re-derive it.
  it "keeps a configured copilot host explicit when the credential changes" do
    token = "tid=1;proxy-ep=proxy.individual.githubcopilot.com;exp=2"
    id = Registry::ProviderId.resolve("copilot")

    [
      {"", token, "https://api.githubcopilot.com"},
      {token, "host-secret", "https://api.individual.githubcopilot.com"},
    ].each do |(initial_key, resolved_key, expected_host)|
      reference = Registry::ProviderRef.configured(id.config(initial_key).not_nil!, "gpt-4o")
      restored = Registry::ProviderRef.from_json(reference.to_json)

      {reference, restored}.each do |build|
        config = build.config(resolved_key).openai
        raise "Copilot is an OpenAI-family preset" unless config
        config.base_url.should eq(expected_host)
        config.api_key.expose.should eq(resolved_key)
      end
    end

    registered = Registry::ProviderRef.registered(id, "gpt-4o")
    config = registered.config(token).openai
    raise "Copilot is an OpenAI-family preset" unless config
    config.base_url.should eq("https://api.individual.githubcopilot.com")
  end
end
