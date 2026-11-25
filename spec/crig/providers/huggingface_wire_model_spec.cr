require "../../spec_helper"

# Hugging Face's router on the v0.43 wire (upstream #2538). Upstream spells the
# provider `openai_vendor!(openai::wire::HUGGINGFACE, "Hugging Face")`, whose
# `Dialect::gateway("huggingface", "https://router.huggingface.co",
# "HUGGINGFACE_API_KEY")` carries both chat rules on the wire: structured output
# is per model on the sub-providers behind it (`supports_response_format:
# false`), chat lives under the router's own `/v1`
# (`completion_path: "/v1/chat/completions"`, the base URL being the bare host),
# and `BodyRewrite::HuggingFaceRouter` qualifies the resolved model for the
# backend the router forwards to. `model_is_modality_path` is what keeps
# transcription and image generation outside the chat wire.
private def huggingface_wire_client(
  base_url : String,
  subprovider : Crig::Providers::HuggingFace::SubProvider = Crig::Providers::HuggingFace::SubProvider.hf_inference,
) : Crig::Providers::HuggingFace::Client
  Crig::Providers::HuggingFace::Client.new("test-key", base_url, subprovider)
end

private def huggingface_wire_unary_body : String
  %({
    "id":"chatcmpl-hf","object":"chat.completion","created":1,"model":"meta-llama/Meta-Llama-3.1-8B-Instruct",
    "choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":"router answer"}}],
    "usage":{"prompt_tokens":2,"completion_tokens":1,"total_tokens":3}
  })
end

private def huggingface_wire_tool : Crig::Completion::ToolDefinition
  Crig::Completion::ToolDefinition.new(
    "alpha",
    "Alpha tool",
    JSON.parse(%({"type":"object","properties":{},"required":[]})),
  )
end

private def huggingface_wire_prompt(text : String = "hello") : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user(text)],
  )
end

describe Crig::Providers::HuggingFace::CompletionModel do
  it "posts the shared body to the router's /v1 path with the legacy cap" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(huggingface_wire_unary_body)
    end
    next unless server

    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("use a tool")],
      preamble: "Be concise",
      tools: [huggingface_wire_tool],
      tool_choice: Crig::Completion::ToolChoice.specific(["alpha"]),
      max_tokens: 64_i64,
      output_schema: JSON.parse(%({"title":"Answer","type":"object","properties":{}})),
    )

    response = huggingface_wire_client(server.base_url)
      .completion_model("meta-llama/Meta-Llama-3.1-8B-Instruct")
      .completion(request)

    sent = server.requests.first
    sent.method.should eq("POST")
    # The base URL is the bare host, so the dialect's path carries its own `/v1`
    # — and the sub-provider is not a URL segment.
    sent.path.should eq("/v1/chat/completions")
    sent.headers["Authorization"].should eq("Bearer test-key")

    posted = JSON.parse(sent.body)
    posted["model"].as_s.should eq("meta-llama/Meta-Llama-3.1-8B-Instruct")
    posted["messages"][0]["role"].as_s.should eq("system")
    posted["messages"][0]["content"].to_json.should contain("Be concise")
    posted["tools"][0]["type"].as_s.should eq("function")
    posted["tools"][0]["function"]["name"].as_s.should eq("alpha")
    # A specific choice reaches the endpoint as the wire spells it.
    posted["tool_choice"]["type"].as_s.should eq("function")
    posted["tool_choice"]["function"]["name"].as_s.should eq("alpha")
    # The router keeps the legacy output cap upstream's dialect names.
    posted["max_tokens"].as_i64.should eq(64_i64)
    posted.as_h.has_key?("max_completion_tokens").should be_false
    # Structured output is per model behind the router, so no `response_format`.
    posted.as_h.has_key?("response_format").should be_false
    # A unary body carries no `stream` key, as the wire sends it.
    posted.as_h.has_key?("stream").should be_false

    response.choice.first.text.not_nil!.text.should eq("router answer")
    response.provider.should eq("huggingface")
    # The wire keeps the whole reply as `raw_response`.
    JSON.parse(response.raw_response.to_json)["choices"].as_a.first["finish_reason"].as_s.should eq("stop")
    server.close
  end

  it "qualifies a Fireworks model exactly once and leaves other routes alone" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(huggingface_wire_unary_body)
    end
    next unless server

    # Fireworks addresses models by a qualified id, and the rewrite reads the
    # resolved model, so the provider must not pre-qualify it.
    fireworks = huggingface_wire_client(server.base_url, Crig::Providers::HuggingFace::SubProvider.fireworks)
      .completion_model("deepseek-v3")
    fireworks.completion(huggingface_wire_prompt)
    JSON.parse(server.requests.last.body)["model"].as_s
      .should eq("accounts/fireworks/models/deepseek-v3")

    # Idempotent: an already-qualified per-request override is not prefixed twice.
    override = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("hello")],
      model: "accounts/fireworks/models/deepseek-v3",
    )
    fireworks.completion(override)
    JSON.parse(server.requests.last.body)["model"].as_s
      .should eq("accounts/fireworks/models/deepseek-v3")

    # A route this build does not name addresses models unchanged.
    huggingface_wire_client(server.base_url, Crig::Providers::HuggingFace::SubProvider.custom("my-route"))
      .completion_model("deepseek-v3")
      .completion(huggingface_wire_prompt)
    JSON.parse(server.requests.last.body)["model"].as_s.should eq("deepseek-v3")
    server.close
  end

  it "streams text with the terminal record the reply built" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "text/event-stream"
      context.response.print(
        %(data: {"id":"chatcmpl-hf-stream","model":"meta-llama/Meta-Llama-3.1-8B-Instruct",) +
        %("object":"chat.completion.chunk","choices":[{"index":0,"delta":{"content":"hello "}}]}\n\n)
      )
      context.response.flush
      context.response.print(
        %(data: {"id":"chatcmpl-hf-stream","model":"meta-llama/Meta-Llama-3.1-8B-Instruct",) +
        %("object":"chat.completion.chunk","choices":[{"index":0,"delta":{"content":"world"},"finish_reason":"stop"}],) +
        %("usage":{"prompt_tokens":2,"completion_tokens":2,"total_tokens":4}}\n\n)
      )
      context.response.print("data: [DONE]\n\n")
    end
    next unless server

    response = huggingface_wire_client(server.base_url)
      .completion_model("meta-llama/Meta-Llama-3.1-8B-Instruct")
      .stream(huggingface_wire_prompt)
    texts = [] of String
    response.each_item do |item|
      texts << item.text.not_nil!.text if item.kind.text?
    end

    texts.should eq(["hello ", "world"])
    # The wire records the chunk id as the message id.
    response.message_id.should eq("chatcmpl-hf-stream")

    final = response.stream_final.not_nil!
    final_raw = JSON.parse(final.raw.to_json)
    # The stream's `raw` is the `chat.completion` body a unary reply is.
    final_raw["object"].as_s.should eq("chat.completion")
    final_raw["choices"][0]["finish_reason"].as_s.should eq("stop")
    final.usage.input_tokens.should eq(2)
    final.response_id.should eq("chatcmpl-hf-stream")

    posted = JSON.parse(server.requests.first.body)
    posted["stream"].as_bool.should be_true
    posted["stream_options"]["include_usage"].as_bool.should be_true
    server.close
  end

  it "keeps image generation on the router's model path" do
    # `model_is_modality_path` addresses the model as the endpoint's path, so
    # the modality half never goes through the chat wire. Upstream's
    # `modality_uri` resolves `{base}/{model}` without the sub-route slug — its
    # own modality test pins `https://router.huggingface.co/stabilityai/...` —
    # so the port's v0.42 `/hf-inference/models/` prefix is gone.
    server = LocalSpecServer.start do |context|
      context.response.content_type = "image/png"
      context.response.print("PNG")
    end
    next unless server

    response = huggingface_wire_client(server.base_url)
      .image_generation(Crig::Providers::HuggingFace::Flux1)
      .call(Crig::ImageGenerationRequest.new("draw", 256, 256))

    response.image.should eq("PNG".to_slice)
    server.requests.first.path
      .should eq("/#{Crig::Providers::HuggingFace::Flux1}")
    server.close
  end

  it "refuses transcription on a sub-provider that does not serve it" do
    # Upstream `OpenAIConfig#modality_uri`: only the router's own inference
    # backend serves the endpoints that address the model through the URL.
    client = huggingface_wire_client(
      "http://127.0.0.1:1",
      Crig::Providers::HuggingFace::SubProvider.together,
    )

    expect_raises(Crig::Client::ProviderClientError, "transcription endpoint is not supported yet for together") do
      client.transcription(Crig::Providers::HuggingFace::WHISPER_LARGE_V3)
        .call(Crig::TranscriptionRequest.new("audio".to_slice, "speech.wav"))
    end
  end
end
