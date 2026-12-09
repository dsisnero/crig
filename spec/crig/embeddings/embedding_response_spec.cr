require "../../spec_helper"

# Upstream `embeddings/embedding.rs::EmbeddingResponse::from_vectors`: a wire
# that receives bare vectors builds its reply from them, leaving the document
# slot empty for the operation's fold to pair with the input it belongs to — a
# reply is not trusted to echo its inputs back. v0.44 retired the separate
# `ImageEmbeddingResponse`, so one reply type answers a text or an image request.
private alias Reply = Crig::Embeddings::EmbeddingResponse

describe "Crig::Embeddings::EmbeddingResponse.from_vectors" do
  it "carries the vectors with an empty document slot and the provider facts" do
    reply = Reply.from_vectors(
      [[0.25, -0.5], [1.0]],
      usage: Crig::Completion::Usage.new(input_tokens: 2, total_tokens: 2),
      provider: "cohere",
      model: "embed-english-v3.0",
      response_id: "reply-1",
    )

    reply.embeddings.map(&.document).should eq(["", ""])
    reply.embeddings.map(&.vec).should eq([[0.25, -0.5], [1.0]])
    reply.usage.input_tokens.should eq(2)
    reply.provider.should eq("cohere")
    reply.model.should eq("embed-english-v3.0")
    reply.response_id.should eq("reply-1")
  end

  it "defaults the provider facts a wire does not state" do
    reply = Reply.from_vectors([[0.5]])

    reply.embeddings.first.vec.should eq([0.5])
    reply.usage.input_tokens.should be_nil
    reply.provider.should eq("")
    reply.model.should be_nil
  end
end
