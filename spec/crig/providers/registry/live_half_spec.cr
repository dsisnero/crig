require "../../../spec_helper"

# The registry's live half (upstream `providers/registry.rs`, #2538): a stored
# selection or reference becomes a running model, through `Driver::DynModel`.
private alias Registry = Crig::Providers::Registry

private def a_completion_reply : Bytes
  (%({"id":"cmpl-1","model":"gpt-4.1-nano",) +
    %("choices":[{"index":0,"finish_reason":"stop",) +
    %("message":{"role":"assistant","content":"pong"}}],) +
    %("usage":{"prompt_tokens":3,"completion_tokens":1,"total_tokens":4}})).to_slice
end

private def a_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("ping")],
  )
end

describe "a provider configuration's live half" do
  it "builds an erased completion model that names its own vendor" do
    client = HttpTransportSpecClient.new(a_completion_reply)
    # A Chat-route gateway, so the canned `chat.completion` reply is the one its
    # decoder reads (the OpenAI preset routes to `/responses`).
    config = Registry::ProviderConfig.for(Registry::ProviderId.resolve("deepseek"), "sk-test")

    model = config.completion_model("deepseek-chat", client)
    model.name.should eq("deepseek")
    model.id.should eq("deepseek-chat")

    response = model.call(a_request)
    response.text.should eq("pong")
    response.provider.should eq("deepseek")

    # The door it used is the vendor's own endpoint, not a guess.
    client.unary_requests.size.should eq(1)
    client.unary_requests.first.resource.should eq("/chat/completions")
  end

  it "reaches each format's own endpoint from the same config type" do
    openai = Registry::ProviderConfig.for(Registry::ProviderId.resolve("deepseek"), "sk-test")
      .completion_model("deepseek-chat", HttpTransportSpecClient.new(a_completion_reply))
    anthropic = Registry::ProviderConfig.for(Registry::ProviderId.resolve("anthropic"), "sk-ant")
      .completion_model("claude-3-5-sonnet", HttpTransportSpecClient.new(
        (%({"id":"msg_1","type":"message","role":"assistant",) +
         %("model":"claude-3-5-sonnet",) +
         %("content":[{"type":"text","text":"pong"}],) +
         %("stop_reason":"end_turn",) +
         %("usage":{"input_tokens":3,"output_tokens":1}})).to_slice,
      ))

    openai.name.should eq("deepseek")
    anthropic.name.should eq("anthropic")
    # Anthropic requires an output budget, as its own dialect states.
    anthropic.call(
      Crig::Completion::Request::CompletionRequest.new(
        [Crig::Completion::Message.user("ping")],
        max_tokens: 64_i64,
      ),
    ).text.should eq("pong")
  end

  it "states the gap for the family whose completion wire is not ported" do
    # Gemini's generate-content wire is Phase 9's deferred work, so the live half
    # cannot build one; it says so instead of returning a model that cannot send.
    config = Registry::ProviderConfig.gemini(Crig::Providers::Gemini::GeminiConfig.new("key"))
    expect_raises(Crig::ProviderError) do
      config.completion_model("gemini-1.5-pro", HttpTransportSpecClient.new)
    end
  end
end

describe "a provider reference's live half" do
  it "builds its model with an explicit credential and a transport" do
    # A Chat-route gateway, so the reference's canned reply is the one its
    # decoder reads.
    config = Registry::ProviderConfig.for(Registry::ProviderId.resolve("deepseek"), "")
    reference = Registry::ProviderRef.configured(config, "deepseek-chat")

    client = HttpTransportSpecClient.new(a_completion_reply)
    model = reference.completion_model_with("sk-test", client)

    model.id.should eq("deepseek-chat")
    model.call(a_request).text.should eq("pong")
    # The reference is a recipe: the credential arrives here, and the request
    # carries it as the provider expects.
    client.unary_requests.first.headers["Authorization"].should eq("Bearer sk-test")
  end

  it "builds its model from the environment when the host supplies none" do
    ENV["DEEPSEEK_API_KEY"] = "sk-from-env"
    begin
      reference = Registry::ProviderRef.registered(Registry::ProviderId.resolve("deepseek"), "deepseek-chat")
      client = HttpTransportSpecClient.new(a_completion_reply)

      model = reference.completion_model(client)
      model.call(a_request).text.should eq("pong")
      client.unary_requests.first.headers["Authorization"].should eq("Bearer sk-from-env")
    ensure
      ENV.delete("DEEPSEEK_API_KEY")
    end
  end
end
