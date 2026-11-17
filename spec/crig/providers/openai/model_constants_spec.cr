require "../../../spec_helper"

module Crig::Providers::OpenAI
  describe "OpenAI model constants" do
    it "defines GPT_5_6" do
      GPT_5_6.should eq("gpt-5.6")
    end

    it "defines GPT_5_6 variants" do
      GPT_5_6_SOL.should eq("gpt-5.6-sol")
      GPT_5_6_TERRA.should eq("gpt-5.6-terra")
      GPT_5_6_LUNA.should eq("gpt-5.6-luna")
    end

    # Ported from `providers/openai/embedding/tests.rs`
    # (`known_openai_models_resolve_their_default_width`).
    it "resolves the documented embedding width of a known model" do
      model_dimensions_from_identifier(TEXT_EMBEDDING_3_LARGE).should eq(3072)
      model_dimensions_from_identifier(TEXT_EMBEDDING_3_SMALL).should eq(1536)
      model_dimensions_from_identifier(TEXT_EMBEDDING_ADA_002).should eq(1536)
      model_dimensions_from_identifier("some-other-model").should be_nil
    end
  end
end
