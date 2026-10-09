require "../../../spec_helper"

describe "Crig::Providers::Ollama model catalog" do
  describe "embedding model constants" do
    it "exposes the current library embeddings" do
      Crig::Providers::Ollama::ALL_MINILM.should eq("all-minilm")
      Crig::Providers::Ollama::NOMIC_EMBED_TEXT.should eq("nomic-embed-text")
      Crig::Providers::Ollama::MXBAI_EMBED_LARGE.should eq("mxbai-embed-large")
      Crig::Providers::Ollama::BGE_M3.should eq("bge-m3")
      Crig::Providers::Ollama::EMBEDDINGGEMMA.should eq("embeddinggemma")
      Crig::Providers::Ollama::QWEN3_EMBEDDING.should eq("qwen3-embedding")
    end
  end

  describe "completion model constants" do
    it "exposes the refreshed completion catalog" do
      Crig::Providers::Ollama::LLAMA3_2.should eq("llama3.2")
      Crig::Providers::Ollama::LLAMA3_1.should eq("llama3.1")
      Crig::Providers::Ollama::LLAMA3_3.should eq("llama3.3")
      Crig::Providers::Ollama::LLAMA4.should eq("llama4")
      Crig::Providers::Ollama::LLAVA.should eq("llava")
      Crig::Providers::Ollama::MISTRAL.should eq("mistral")
      Crig::Providers::Ollama::MISTRAL_SMALL3_2.should eq("mistral-small3.2")
      Crig::Providers::Ollama::GEMMA3.should eq("gemma3")
      Crig::Providers::Ollama::GEMMA4.should eq("gemma4")
      Crig::Providers::Ollama::QWEN3.should eq("qwen3")
      Crig::Providers::Ollama::QWEN3_5.should eq("qwen3.5")
      Crig::Providers::Ollama::QWEN3_6.should eq("qwen3.6")
      Crig::Providers::Ollama::QWEN3_8.should eq("qwen3.8")
      Crig::Providers::Ollama::QWEN3_CODER.should eq("qwen3-coder")
      Crig::Providers::Ollama::DEEPSEEK_R1.should eq("deepseek-r1")
      Crig::Providers::Ollama::DEEPSEEK_V3_1.should eq("deepseek-v3.1")
      Crig::Providers::Ollama::GPT_OSS.should eq("gpt-oss")
      Crig::Providers::Ollama::PHI4.should eq("phi4")
    end
  end

  describe ".model_dimensions_from_identifier" do
    it "returns the documented dimension for published embedding models" do
      Crig::Providers::Ollama.model_dimensions_from_identifier("all-minilm").should eq(384)
      Crig::Providers::Ollama.model_dimensions_from_identifier("nomic-embed-text").should eq(768)
      Crig::Providers::Ollama.model_dimensions_from_identifier("mxbai-embed-large").should eq(1024)
      Crig::Providers::Ollama.model_dimensions_from_identifier("bge-m3").should eq(1024)
      Crig::Providers::Ollama.model_dimensions_from_identifier("embeddinggemma").should eq(768)
    end

    it "returns nil when no dimension is published" do
      Crig::Providers::Ollama.model_dimensions_from_identifier("qwen3-embedding").should be_nil
      Crig::Providers::Ollama.model_dimensions_from_identifier("unknown-model").should be_nil
    end
  end
end
