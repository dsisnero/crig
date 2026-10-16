require "../../spec_helper"

# Ported from `providers/copilot/tests.rs` (upstream #2632).
describe "Copilot editor-identity headers (v0.43)" do
  it "declares the chat panel by default and edits when requested" do
    panel = Crig::Providers::Copilot.default_headers("token", "user", false, Crig::Providers::Copilot::Intent::Panel)
    panel["openai-intent"].should eq("conversation-panel")

    edits = Crig::Providers::Copilot.default_headers("token", "user", false, Crig::Providers::Copilot::Intent::Edits)
    edits["openai-intent"].should eq("conversation-edits")
  end

  it "carries the bearer credential and editor identity" do
    headers = Crig::Providers::Copilot.default_headers("token", "agent", false, Crig::Providers::Copilot::Intent::Panel)
    headers["Authorization"].should eq("Bearer token")
    headers["X-Initiator"].should eq("agent")
    headers["copilot-integration-id"].should eq("vscode-chat")
  end

  it "carries the vision header only for a vision request" do
    vision = Crig::Providers::Copilot.default_headers("token", "user", true, Crig::Providers::Copilot::Intent::Panel)
    vision["copilot-vision-request"].should eq("true")

    text = Crig::Providers::Copilot.default_headers("token", "user", false, Crig::Providers::Copilot::Intent::Panel)
    text.has_key?("copilot-vision-request").should be_false
  end

  it "derives the api endpoint from a token's proxy segment" do
    Crig::Providers::Copilot::Client.base_url_from_token(
      "tid=1;proxy-ep=proxy.individual.githubcopilot.com;exp=2"
    ).should eq("https://api.individual.githubcopilot.com")
    Crig::Providers::Copilot::Client.base_url_from_token(
      "tid=1;proxy-ep=https://proxy.individual.githubcopilot.com;exp=2"
    ).should eq("https://api.individual.githubcopilot.com")
    Crig::Providers::Copilot::Client.base_url_from_token("tid=1;exp=2").should be_nil
  end

  it "rejects unsafe or non-copilot token endpoints" do
    {
      "tid=1;proxy-ep=http://proxy.individual.githubcopilot.com;exp=2",
      "tid=1;proxy-ep=https://evil.example.com;exp=2",
      "tid=1;proxy-ep=://bad;exp=2",
      "tid=1;proxy-ep=;exp=2",
      "tid=1;proxy-ep=https://proxy.individual.githubcopilot.com/base;exp=2",
    }.each do |token|
      Crig::Providers::Copilot::Client.base_url_from_token(token).should be_nil
    end
  end

  it "names the Copilot error under either key" do
    Crig::Providers::Copilot::ChatApiErrorResponse.from_json(%({"message":"rate limit exceeded"}))
      .error_message.should eq("rate limit exceeded")
    Crig::Providers::Copilot::ChatApiErrorResponse.from_json(%({"error":"model not found"}))
      .error_message.should eq("model not found")
    Crig::Providers::Copilot::ChatApiErrorResponse.from_json(%({}))
      .error_message.should eq("unknown error")
  end
end
