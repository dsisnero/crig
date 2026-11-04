require "../../spec_helper"

# Characterization of `wire::Capabilities` (upstream #2613): the constructor
# families, the caller's dimension declaration, and
# `honour_declaration`'s `MismatchedDimensions` contract, whose observable
# behavior the upstream `operation/modality/tests.rs` fold cells and
# `error/tests.rs` message assert.
describe Crig::Wire::Capabilities do
  it "defaults every field and matches an unconfigured allocation" do
    Crig::Wire::Capabilities.new.should eq(Crig::Wire::Capabilities.new)
    capabilities = Crig::Wire::Capabilities.new
    capabilities.max_documents.should eq(0)
    capabilities.ndims.should eq(0)
    capabilities.declared.should be_nil
    capabilities.completion.should eq(Crig::Completion::ProviderCapabilities.new)
  end

  it "builds a completion provider's capabilities" do
    provider = Crig::Completion::ProviderCapabilities.new.with_native_output_tool_composition(true)
    capabilities = Crig::Wire::Capabilities.completion(provider)

    capabilities.completion.should eq(provider)
    capabilities.max_documents.should eq(0)
    capabilities.ndims.should eq(0)
    capabilities.declared.should be_nil
  end

  it "builds an embedding model's batch limit and width with no width declared" do
    capabilities = Crig::Wire::Capabilities.embedding(5, 10)

    capabilities.max_documents.should eq(5)
    capabilities.ndims.should eq(10)
    capabilities.declared.should be_nil
  end

  it "builds a reranking model's batch limit without a width" do
    capabilities = Crig::Wire::Capabilities.rerank(32)

    capabilities.max_documents.should eq(32)
    capabilities.ndims.should eq(0)
    capabilities.declared.should be_nil
  end

  it "records the width the caller named" do
    Crig::Wire::Capabilities.embedding(5, 10).declaring(10).declared.should eq(10)
    Crig::Wire::Capabilities.embedding(5, 10).declaring(nil).declared.should be_nil
  end

  describe "#honour_declaration" do
    it "accepts every width when the caller declared none" do
      capabilities = Crig::Wire::Capabilities.embedding(5, 10)
      capabilities.honour_declaration("mock", [1, 2, 3])
      capabilities.honour_declaration("mock", [] of Int32)
    end

    it "treats a zero declaration as unknown rather than a claim" do
      capabilities = Crig::Wire::Capabilities.embedding(5, 0).declaring(0)
      capabilities.honour_declaration("mock", [1024])
    end

    it "accepts vectors matching a positive declaration" do
      capabilities = Crig::Wire::Capabilities.embedding(5, 128).declaring(128)
      capabilities.honour_declaration("mock", [128, 128])
    end

    it "rejects the first width differing from a positive declaration" do
      capabilities = Crig::Wire::Capabilities.embedding(5, 128).declaring(128)

      error = expect_raises(Crig::ProviderError) do
        capabilities.honour_declaration("llamacpp", [128, 1024])
      end

      error.kind.should eq(Crig::ErrorKind::Response)
      error.retryable?.should be_false
      dimensions = error.dimensions.should_not be_nil
      dimensions.provider.should eq("llamacpp")
      dimensions.requested.should eq(128)
      dimensions.returned.should eq(1024)
      error.message.should eq(
        "llamacpp embedding response returned 1024-dimension vectors, but the model was " \
        "created with 128 dimensions; this provider does not resize embeddings"
      )
    end
  end
end
