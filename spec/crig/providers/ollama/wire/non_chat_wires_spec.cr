require "../../../../spec_helper"

# Ported from `providers/ollama/wire/tests.rs` (upstream #2538): the daemon's two
# non-chat wires. `POST /api/embed` reports the width the model publishes and
# pairs its vectors with the texts that were sent (the daemon never echoes
# them), and `GET /api/tags` lists every installed model in one page.
private def ollama_config(base_url : String = "http://localhost:11434", api_key : String = "")
  Crig::Providers::Ollama::OllamaConfig.new(base_url: base_url, api_key: api_key)
end

private def ollama_embedding_reply(texts : Array(String), reply : String) : Crig::Embeddings::EmbeddingResponse
  model = Crig::Driver::Model.new(
    ollama_config.embedding("all-minilm", nil),
    WireSpecLocalTransport.new([Crig::HttpClient::WireFrame.text(reply)], document: JSON.parse(reply)),
  )
  model.call(texts)
end

describe Crig::Providers::Ollama::Wire do
  describe "the embedding wire (upstream #2538)" do
    it "reports the model's published width, or the caller's" do
      ollama_config.embedding("all-minilm", nil).describe.capabilities
        .should eq(Crig::Wire::Capabilities.embedding(1024, 384))

      # A family whose width varies by size takes the caller's.
      ollama_config.embedding("qwen3-embedding", 2048).describe.capabilities
        .should eq(Crig::Wire::Capabilities.embedding(1024, 2048))
    end

    it "encodes the daemon's own route, model and input" do
      encoded = ollama_config.embedding("all-minilm", nil).encode(
        ["first", "second"],
        Crig::Wire::Mode::Unary,
      )

      encoded.request.resource.should eq("http://localhost:11434/api/embed")
      JSON.parse(String.new(encoded.body.bytes.not_nil!)).should eq(
        JSON.parse(%({"model":"all-minilm","input":["first","second"]}))
      )
    end

    it "pairs its vectors with the texts that were sent, counting every token as input" do
      reply = %({"model":"all-minilm","embeddings":[[0.5,-0.25],[0.125,0.0]],) +
              %("total_duration":1000,"load_duration":10,"prompt_eval_count":6})

      response = ollama_embedding_reply(["first", "second"], reply)

      response.embeddings.map { |embedding| {embedding.document, embedding.vec} }.should eq([
        {"first", [0.5, -0.25]},
        {"second", [0.125, 0.0]},
      ])
      response.model.should eq("all-minilm")
      # Ollama counts the prompt it embedded and nothing else.
      response.usage.input_tokens.should eq(6)
      response.usage.total_tokens.should eq(6)
      response.usage.output_tokens.should be_nil
    end

    it "reads the daemon's timings and token count at the unsigned width" do
      reply = Crig::Providers::Ollama::Wire::OllamaEmbeddingResponse.from_json_value(JSON.parse(
        %({"model":"all-minilm","embeddings":[],"total_duration":5000000000,) +
        %("load_duration":10,"prompt_eval_count":6})
      ))

      # A duration the daemon reports past the signed 32-bit range still reads.
      reply.total_duration.should eq(5_000_000_000_u64)
      reply.load_duration.should eq(10_u64)
      reply.prompt_eval_count.should eq(6_u64)
    end

    it "keeps the reply's whole body as raw" do
      reply = %({"model":"all-minilm","embeddings":[[0.5,-0.25]],"prompt_eval_count":6,"unmodeled":"kept"})

      response = ollama_embedding_reply(["first"], reply)

      response.raw.as_h["unmodeled"]?.should eq(JSON::Any.new("kept"))
    end
  end

  describe "the model-listing wire (upstream #2538)" do
    it "reads every installed model from one unpaged page" do
      reply = <<-JSON
        {"models":[
          {"name":"all-minilm:latest","model":"all-minilm:latest",
           "modified_at":"2026-06-19T17:15:40.188240254-07:00","size":45960996},
          {"name":"qwen3:4b","model":"qwen3:4b",
           "modified_at":"2026-06-19T16:26:52.429441648-07:00","size":2497293931}
        ]}
        JSON
      model = Crig::Driver::Model.new(
        ollama_config.models,
        WireSpecLocalTransport.new([Crig::HttpClient::WireFrame.text(reply)]),
      )

      page = model.list

      page.data.map(&.id).should eq(["all-minilm:latest", "qwen3:4b"])
      page.data.map(&.name).should eq(["all-minilm:latest", "qwen3:4b"])
    end

    it "addresses the tag route" do
      encoded = ollama_config.models.encode(nil, Crig::Wire::Mode::Unary)

      encoded.request.method.should eq("GET")
      encoded.request.resource.should eq("http://localhost:11434/api/tags")
    end
  end

  describe "the daemon's credential" do
    it "sends no authorization header unless one was configured" do
      local = ollama_config.embedding("all-minilm", nil).encode(
        ["first"],
        Crig::Wire::Mode::Unary,
      )
      local.request.headers.has_key?("Authorization").should be_false

      proxy = ollama_config(api_key: "ollama-proxy-key").models.encode(nil, Crig::Wire::Mode::Unary)
      proxy.request.headers["Authorization"].should eq("Bearer ollama-proxy-key")
    end
  end
end
