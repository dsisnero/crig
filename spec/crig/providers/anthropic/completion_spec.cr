require "../../../spec_helper"

describe Crig::Providers::Anthropic::CacheControl do
  it "serializes ephemeral cache controls with and without ttl" do
    Crig::Providers::Anthropic::CacheControl.ephemeral.to_json.should eq(%({"type":"ephemeral"}))
    Crig::Providers::Anthropic::CacheControl.ephemeral_1h.to_json.should eq(%({"type":"ephemeral","ttl":"1h"}))
  end
end

describe Crig::Providers::Anthropic::CompletionModel do
end
