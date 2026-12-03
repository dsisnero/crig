require "../../../support/anthropic_native"

describe "Messages cache option encoding" do
  it "serializes ephemeral markers with and without ttl" do
    {Crig::Completion::Options::CacheRetention::Short => JSON.parse(%({"type":"ephemeral"})), Crig::Completion::Options::CacheRetention::Long => JSON.parse(%({"type":"ephemeral","ttl":"1h"}))}.each do |cache, expected|
      request = AnthropicNative.request(Crig::Completion::Options::GenerationOptions.new(cache: cache))
      AnthropicNative.sent(request)["cache_control"].should eq(expected)
    end
  end
end
