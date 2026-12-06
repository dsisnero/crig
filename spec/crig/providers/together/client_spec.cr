require "../../../spec_helper"

# Together AI on the pinned surface (upstream `openai_vendor!` on the `TOGETHER`
# dialect, #2656): the client builds the shared OpenAI-compatible wires for chat,
# embeddings and model listing, and only the pin's model constants are public.
private alias TogClient = Crig::Providers::Together::Client
private alias TogTogether = Crig::Providers::Together

private TOGETHER_CHAT_REPLY = %({"id":"chatcmpl-1","object":"chat.completion","created":1,) +
                              %("model":"meta-llama/Meta-Llama-3.1-70B-Instruct-Turbo",) +
                              %("choices":[{"index":0,"finish_reason":"stop",) +
                              %("message":{"role":"assistant","content":"together answer"}}],) +
                              %("usage":{"prompt_tokens":2,"completion_tokens":1,"total_tokens":3}})
private TOGETHER_EMBED_REPLY = %({"object":"list","model":"BAAI/bge-base-en-v1.5",) +
                               %("data":[{"object":"embedding","index":0,"embedding":[0.5,-0.25]},) +
                               %({"object":"embedding","index":1,"embedding":[0.125,0.0]}],) +
                               %("usage":{"prompt_tokens":3,"total_tokens":3}})

private def together_client(base_url : String) : TogClient
  TogClient.new("test-key", base_url)
end

describe "Together AI's client on the OpenAI-compatible dialect" do
  it "builds the chat wire on the dialect's own /v1 path" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(TOGETHER_CHAT_REPLY)
    end
    raise "localhost required" unless server
    begin
      response = together_client(server.base_url).chat(TogTogether::LLAMA_3_1_70B_INSTRUCT_TURBO)
        .call(Crig::Completion::Request::CompletionRequest.new(
          chat_history: [Crig::Completion::Message.user("hi")],
        ))

      response.text.should eq("together answer")
      response.origin.provider.should eq("together")
      server.requests.last.method.should eq("POST")
      server.requests.last.path.should eq("/v1/chat/completions")
      server.requests.last.headers["Authorization"].should eq("Bearer test-key")
      JSON.parse(server.requests.last.body)["model"].as_s
        .should eq(TogTogether::LLAMA_3_1_70B_INSTRUCT_TURBO)
    ensure
      server.close
    end
  end

  it "embeds through the shared embedding wire" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(TOGETHER_EMBED_REPLY)
    end
    raise "localhost required" unless server
    begin
      response = together_client(server.base_url).embedding(TogTogether::BGE_BASE_EN_V1_5)
        .call(["alpha", "beta"])

      response.embeddings.map { |embedding| {embedding.document, embedding.vec} }.should eq([
        {"alpha", [0.5, -0.25]},
        {"beta", [0.125, 0.0]},
      ])
      response.usage.input_tokens.should eq(3)
      server.requests.last.path.should eq("/v1/embeddings")
      sent = JSON.parse(server.requests.last.body)
      sent["model"].as_s.should eq(TogTogether::BGE_BASE_EN_V1_5)
      sent["input"].as_a.map(&.as_s).should eq(["alpha", "beta"])
    ensure
      server.close
    end
  end

  it "lists the served models through the shared listing wire" do
    reply = %({"object":"list","data":[{"id":"meta-llama/Meta-Llama-3.1-70B-Instruct-Turbo",) +
            %("object":"model"},{"id":"BAAI/bge-base-en-v1.5","object":"model"}]})
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(reply)
    end
    raise "localhost required" unless server
    begin
      models = together_client(server.base_url).list_models

      models.data.map(&.id).should eq([
        "meta-llama/Meta-Llama-3.1-70B-Instruct-Turbo",
        "BAAI/bge-base-en-v1.5",
      ])
      server.requests.last.method.should eq("GET")
      server.requests.last.path.should eq("/v1/models")
    ensure
      server.close
    end
  end

  # The v0.43 embedding adapter keeps working for the embeddings builder until
  # Phase 13 retires the trait; it is a thin view over the wire now, not a
  # hand-written HTTP client with its own reply DTOs.
  it "embeds through the legacy adapter, which drives the wire" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(TOGETHER_EMBED_REPLY)
    end
    raise "localhost required" unless server
    begin
      embeddings = together_client(server.base_url)
        .embedding_model(TogTogether::BGE_BASE_EN_V1_5)
        .embed_texts(["alpha", "beta"])

      embeddings.map { |embedding| {embedding.document, embedding.vec} }.should eq([
        {"alpha", [0.5, -0.25]},
        {"beta", [0.125, 0.0]},
      ])
      server.requests.last.path.should eq("/v1/embeddings")
    ensure
      server.close
    end
  end
end

describe "Together AI's public model constants" do
  # Upstream `providers/together/completion.rs` keeps eight ids (#2656); the
  # other v0.43 mirror constants are retired, and these eight are catalogued.
  it "are the pin's eight completion ids" do
    completion = [
      TogTogether::LLAMA_3_8B_CHAT_HF,
      TogTogether::LLAMA_3_8B_INSTRUCT,
      TogTogether::LLAMA_3_70B_INSTRUCT,
      TogTogether::LLAMA_2_70B_CHAT_TOGETHER,
      TogTogether::MIXTRAL_8X7B_INSTRUCT_V0_1,
      TogTogether::LLAMA_3_1_8B_INSTRUCT_TURBO,
      TogTogether::LLAMA_3_1_70B_INSTRUCT_TURBO,
      TogTogether::QWEN2_5_72B_INSTRUCT_TURBO,
    ]
    completion.size.should eq(8)
    completion.each do |id|
      Crig::Catalog::Catalog.lookup(TogTogether::PROVIDER_NAME, id).should_not be_nil,
        "#{id} is catalogued"
    end
  end

  # Upstream `providers/together/embedding.rs` keeps nine ids.
  it "are the pin's nine embedding ids" do
    embedding = [
      TogTogether::BGE_BASE_EN_V1_5,
      TogTogether::BGE_LARGE_EN_V1_5,
      TogTogether::BERT_BASE_UNCASED,
      TogTogether::M2_BERT_2K_RETRIEVAL_ENCODER_V1,
      TogTogether::M2_BERT_80M_32K_RETRIEVAL,
      TogTogether::M2_BERT_80M_2K_RETRIEVAL,
      TogTogether::M2_BERT_80M_8K_RETRIEVAL,
      TogTogether::SENTENCE_BERT,
      TogTogether::UAE_LARGE_V1,
    ]
    embedding.size.should eq(9)
    embedding.each do |id|
      Crig::Catalog::Catalog.lookup(TogTogether::PROVIDER_NAME, id).should_not be_nil,
        "#{id} is catalogued"
    end
  end
end
