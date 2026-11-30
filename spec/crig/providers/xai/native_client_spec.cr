require "../../../spec_helper"

describe "xAI shared vendor client" do
  it "constructs the shared client with the pinned provider name and Responses route" do
    client = Crig::Providers::XAI.new("key")
    client.should be_a(Crig::Providers::OpenAI::CompletionsClient)
    Crig::Providers::XAI::PROVIDER_NAME.should eq("xai")
    client.config.dialect.name.should eq("xai")
    client.config.completion("grok-4").route.responses?.should be_true
    client.completion_model("grok-4").composes_native_output_with_tools?.should be_false
  end

  it "reads XAI_API_KEY through the shared vendor environment constructor" do
    previous = ENV["XAI_API_KEY"]?
    ENV["XAI_API_KEY"] = "env-key"
    begin
      client = Crig::Providers::XAI.from_env
      client.config.api_key.expose.should eq("env-key")
      client.config.dialect.name.should eq("xai")
      client.base_url.should eq("https://api.x.ai")
    ensure
      if previous
        ENV["XAI_API_KEY"] = previous
      else
        ENV.delete("XAI_API_KEY")
      end
    end
  end
end
