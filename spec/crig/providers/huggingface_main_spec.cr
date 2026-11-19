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
  subprovider : Crig::Providers::HuggingFace::SubProvider = Crig::Providers::HuggingFace::SubProvider.hf_inference,
) : JSON::Any
  wire = chat_wire_config(
    provider: "huggingface",
    base_url: Crig::Providers::HuggingFace::HUGGINGFACE_API_BASE_URL,
    quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.huggingface,
    sub_route: subprovider,
  ).chat(model)
  encoded = wire.encode(request, Crig::Wire::Mode::Unary)
  bytes = encoded.body.bytes || raise "a chat request body is bytes"
  JSON.parse(String.new(bytes))
end

describe Crig::Providers::HuggingFace do
  it "names the whisper transcription models" do
    Crig::Providers::HuggingFace::WHISPER_LARGE_V3.should eq("openai/whisper-large-v3")
    Crig::Providers::HuggingFace::WHISPER_LARGE_V3_TURBO.should eq("openai/whisper-large-v3-turbo")
    Crig::Providers::HuggingFace::WHISPER_SMALL.should eq("openai/whisper-small")
  end

  it "supports client initialization" do
    client = Crig::Providers::HuggingFace::Client.new("dummy-key")
    client_from_builder = Crig::Providers::HuggingFace::Client.builder.api_key("dummy-key").build

    client.api_key.token.should eq("dummy-key")
    client_from_builder.api_key.token.should eq("dummy-key")
    client.base_url.should eq(Crig::Providers::HuggingFace::HUGGINGFACE_API_BASE_URL)
    client.subprovider.kind.hf_inference?.should be_true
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
      subprovider: Crig::Providers::HuggingFace::SubProvider.fireworks,
    )
    payload["model"].as_s.should eq("accounts/fireworks/models/deepseek-v3")
  end

  it "errors when all request messages are filtered out" do
    # Unsealed reasoning belongs to no issuer, so replay drops the only message
    # in the history; the shared conversion refuses the turn before sending.
    request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(
        Crig::Completion::Message.new(
          Crig::Completion::Message::Role::Assistant,
          Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
            Crig::Completion::AssistantContent.reasoning("hidden").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
          ),
        )
      ),
    )

    expect_raises(Crig::ProviderError, /no message is left once reasoning another service issued is left out/) do
      huggingface_wire_body(request, model: "meta/test-model")
    end
  end
end
