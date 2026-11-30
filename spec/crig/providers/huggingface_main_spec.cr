require "../../spec_helper"

# Hugging Face's request rules as the v0.43 wire encodes them (upstream #2538):
# upstream builds the provider with
# `openai_vendor!(openai::wire::HUGGINGFACE, "Hugging Face")`, whose dialect
# turns structured output off (it is per model behind the router), keeps chat
# under the router's own `/v1`, and qualifies the resolved model for the
# sub-provider through `BodyRewrite::HuggingFaceRouter`. These cells pin the
# encoded body directly; `spec/crig/providers/huggingface_wire_model_spec.cr`
# drives the same wire end to end over a socket.
private def huggingface_wire_body(
  request : Crig::Completion::Request::CompletionRequest,
  model : String = Crig::Providers::HuggingFace::META_LLAMA_3_1,
  subprovider : Crig::Providers::OpenAI::Wire::SubRoute = Crig::Providers::OpenAI::Wire::SubRoute.hf_inference,
) : JSON::Any
  wire = chat_wire_config(
    provider: "huggingface",
    base_url: Crig::Providers::OpenAI::Wire::Dialects::HUGGINGFACE.base_url,
    quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.huggingface,
    sub_route: subprovider,
  ).chat(model)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  encoded = wire.encode(prepared, Crig::Wire::Mode::Unary)
  bytes = encoded.body.bytes || raise "a chat request body is bytes"
  JSON.parse(String.new(bytes))
end

describe Crig::Providers::HuggingFace do
  it "names the pinned transcription and image models" do
    Crig::Providers::HuggingFace::WHISPER_LARGE_V3.should eq("openai/whisper-large-v3")
    Crig::Providers::HuggingFace::WHISPER_LARGE_V3_TURBO.should eq("openai/whisper-large-v3-turbo")
    Crig::Providers::HuggingFace::WHISPER_SMALL.should eq("openai/whisper-small")
    Crig::Providers::HuggingFace::ImageGenerationModels::Flux1.should eq("black-forest-labs/FLUX.1-dev")
    Crig::Providers::HuggingFace::ImageGenerationModels::Kolors.should eq("Kwai-Kolors/Kolors")
    Crig::Providers::HuggingFace::ImageGenerationModels::StableDiffusion3.should eq("stabilityai/stable-diffusion-3-medium-diffusers")
    Crig::Providers::HuggingFace::Flux1.should eq(Crig::Providers::HuggingFace::ImageGenerationModels::Flux1)
    Crig::Providers::HuggingFace::Kolors.should eq(Crig::Providers::HuggingFace::ImageGenerationModels::Kolors)
    Crig::Providers::HuggingFace::StableDiffusion3.should eq(Crig::Providers::HuggingFace::ImageGenerationModels::StableDiffusion3)
  end

  it "uses the shared client on the pinned router dialect" do
    client = Crig::Providers::HuggingFace.new("dummy-key")
    client.should be_a(Crig::Providers::OpenAI::CompletionsClient)
    client.api_key.token.should eq("dummy-key")
    client.base_url.should eq("https://router.huggingface.co")
    client.config.dialect.should eq(Crig::Providers::OpenAI::Wire::Dialects::HUGGINGFACE)
    client.config.sub_route.should be_nil
    Crig::Providers::HuggingFace::PROVIDER_NAME.should eq("huggingface")
  end

  it "constructs the shared router client from its credential environment" do
    previous = ENV["HUGGINGFACE_API_KEY"]?
    begin
      ENV["HUGGINGFACE_API_KEY"] = "hf-env-key"
      client = Crig::Providers::HuggingFace.from_env
      client.config.dialect.name.should eq("huggingface")
      client.api_key.token.should eq("hf-env-key")
    ensure
      if previous
        ENV["HUGGINGFACE_API_KEY"] = previous
      else
        ENV.delete("HUGGINGFACE_API_KEY")
      end
    end
  end

  it "uses the request model override when present" do
    request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(Crig::Completion::Message.user("Hello")),
      model: "meta-llama/Meta-Llama-3.1-8B-Instruct",
    )

    payload = huggingface_wire_body(request, model: "mistralai/Mistral-7B")
    payload["model"].as_s.should eq("meta-llama/Meta-Llama-3.1-8B-Instruct")
  end

  it "uses the default model when the request does not override it" do
    request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(Crig::Completion::Message.user("Hello")),
    )

    payload = huggingface_wire_body(request, model: "mistralai/Mistral-7B")
    payload["model"].as_s.should eq("mistralai/Mistral-7B")
  end

  it "qualifies the resolved model for the sub-provider the router forwards to" do
    # The rewrite runs on the resolved model, so an override is qualified too.
    request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(Crig::Completion::Message.user("Hello")),
      model: "deepseek-v3",
    )

    payload = huggingface_wire_body(
      request,
      subprovider: Crig::Providers::OpenAI::Wire::SubRoute.fireworks,
    )
    payload["model"].as_s.should eq("accounts/fireworks/models/deepseek-v3")
  end

  it "rejects a history consisting only of failed turns" do
    # Failed turns are omitted by the pinned history adapter.
    turn = Crig::Completion::Message.assistant(Crig::Completion::AssistantMessage.new(
      [Crig::Completion::AssistantContent.text("failed")],
      Crig::Completion::Origin.new("openai.chat", "huggingface", "model"),
      Crig::Completion::StopReason.error("refused"),
    ))
    request = Crig::Completion::Request::CompletionRequest.new(chat_history: [turn])

    expect_raises(Crig::ProviderError, "request has an empty chat history; providers require at least one message") do
      huggingface_wire_body(request, model: "meta/test-model")
    end
  end
end
