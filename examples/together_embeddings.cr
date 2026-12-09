require "../src/crig"

module Crig::Examples::TogetherEmbeddings
  MODEL = Crig::Providers::Together::M2_BERT_80M_8K_RETRIEVAL

  struct Greetings
    include Crig::Embeddings::Embed

    getter message : String

    def initialize(@message : String)
    end

    def embed(embedder : Crig::Embeddings::TextEmbedder) : Nil
      embedder.embed(message)
    end
  end

  def self.build_embeddings(
    client,
    model : String = MODEL,
  )
    Crig::Embeddings::EmbeddingsBuilder.new(client.embedding(model))
      .document(Greetings.new("Hello, world!"))
      .document(Greetings.new("Goodbye, world!"))
  end
end
