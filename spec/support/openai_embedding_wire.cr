require "../spec_helper"

# Helpers for the OpenAI embeddings/models wire cells
# (`providers/openai/wire/modality/tests.rs`): the batch the cassettes were
# recorded against, a dialect's embedding wire, and its encoded body.
module OpenAIWireSpec
  DOCUMENTS = [
    "Rust values memory safety and predictable performance.",
    "Streaming responses arrive incrementally instead of all at once.",
    "Embeddings turn text into numeric vectors for similarity search.",
  ]

  def self.wire(
    dialect : Crig::Providers::OpenAI::Wire::Dialect,
    model : String,
    ndims : Int32? = nil,
  ) : Crig::Providers::OpenAI::Wire::Embeddings
    Crig::Providers::OpenAI::OpenAIConfig.with_key(dialect, "k").embedding(model, ndims)
  end

  def self.config(dialect : Crig::Providers::OpenAI::Wire::Dialect) : Crig::Providers::OpenAI::OpenAIConfig
    Crig::Providers::OpenAI::OpenAIConfig.with_key(dialect, "k")
  end

  def self.body_of(encoded : Crig::Wire::Encoded) : JSON::Any
    JSON.parse(String.new(encoded.body.bytes || Bytes.empty))
  end

  def self.json(value : String) : JSON::Any
    JSON.parse(value)
  end
end
