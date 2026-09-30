require "../../../spec_helper"

describe Crig::Providers::Gemini::EmbeddingValues do
  it "deserializes an omitted proto3 empty values array" do
    Crig::Providers::Gemini::EmbeddingValues.from_json(%({})).values.should be_empty
  end
end
