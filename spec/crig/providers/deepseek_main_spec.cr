require "../../spec_helper"

describe Crig::Providers::DeepSeek::Client do
  it "ports the deepseek client initialization" do
    client = Crig::Providers::DeepSeek::Client.new("dummy-key")
    builder_client = Crig::Providers::DeepSeek::Client.builder.api_key("dummy-key").build

    client.api_key.should eq("dummy-key")
    builder_client.api_key.should eq("dummy-key")
    client.default_headers["Authorization"].should eq("Bearer dummy-key")
  end
end
