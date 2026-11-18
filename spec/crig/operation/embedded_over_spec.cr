require "../../spec_helper"

# The embedding fold's constructor that reads the call it belongs to (upstream
# `operation::modality`'s `Embedded::over`): the provider name and the declared
# capabilities are the wire's, so the fold checks the reply against the width the
# endpoint published rather than against anything a caller restates.
private alias Embedded = Crig::Operation::Embedded

private def embedding_call : Crig::Wire::Call
  descriptor = Crig::Wire::Descriptor.new("openai")
    .model("text-embedding-3-small")
    .capabilities(Crig::Wire::Capabilities.embedding(2048, 3))
  Crig::Wire::Call.new(descriptor, Crig::Wire::Mode::Unary)
end

describe Embedded do
  it "reads its provider and declared width off the call" do
    fold = Embedded.over(["a", "b"], embedding_call)

    fold.provider.should eq("openai")
    fold.capabilities.ndims.should eq(3)
    fold.capabilities.max_documents.should eq(2048)
    fold.documents.should eq(["a", "b"])
  end
end
