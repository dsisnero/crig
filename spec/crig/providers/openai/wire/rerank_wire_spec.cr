require "../../../../spec_helper"

# Ported from `providers/openai/wire/modality/tests.rs`
# (`a_rerank_request_is_the_jina_shape`): the OpenAI-compatible rerank wire
# speaks the Jina shape — a flat `query`/`documents`/`model`/`top_n` body with
# the model named in it — and reports the batching hint its consumer trait asks
# for.
private def rerank_wire(dialect : Crig::Providers::OpenAI::Wire::Dialect) : Crig::Providers::OpenAI::Wire::Rerank
  Crig::Providers::OpenAI::OpenAIConfig.with_key(dialect, "").rerank("bge-reranker-v2-m3")
end

private def rerank_encoded(dialect : Crig::Providers::OpenAI::Wire::Dialect) : Crig::Wire::Encoded
  wire = rerank_wire(dialect).with_top_n(2)
  wire.encode(
    Crig::Operation::Rerank::Request.new(
      query: "q",
      documents: ["a", "b", "c"],
    ),
    Crig::Wire::Mode::Unary,
  )
end

describe Crig::Providers::OpenAI::Wire::Rerank do
  it "encodes the Jina shape a compatible server takes" do
    encoded = rerank_encoded(Crig::Providers::OpenAI::Wire::Dialects::LLAMACPP)

    encoded.request.resource.should eq("/v1/rerank")
    body = JSON.parse(String.new(encoded.body.bytes.not_nil!))
    body.should eq(JSON.parse(%({
      "query":"q","documents":["a","b","c"],"model":"bge-reranker-v2-m3","top_n":2
    })))
  end

  it "reports the batching hint its consumer trait asks for" do
    rerank_wire(Crig::Providers::OpenAI::Wire::Dialects::LLAMACPP)
      .describe.capabilities.max_documents.should eq(1024)
  end
end
