require "../../../spec_helper"

# Copilot's model-listing wire (upstream `providers/copilot/model_listing.rs`):
# one `GET /models` whose reply is the whole catalogue, each entry carrying its
# modality under `capabilities.type`, and the editor envelope the calling client
# stamps onto the request.
private alias CopilotModels = Crig::Providers::Copilot::Models
private alias CopilotConfig = Crig::Providers::Copilot::CopilotConfig
private CATALOGUE_REPLY = %({"data":[{"id":"gpt-4.1","name":"GPT-4.1","vendor":"openai","capabilities":{"type":"chat"}},{"id":"text-embedding-3-small","name":"Embedding 3 Small","vendor":"openai","capabilities":{"type":"embeddings"}}]})

describe CopilotModels do
  it "lists the whole catalogue in one GET, and normalizes each entry" do
    config = CopilotConfig.new(Crig::Wire::Secret.from("token"), "http://127.0.0.1:1")
    transport = WireSpecLocalTransport.new(
      [Crig::HttpClient::WireFrame.text(CATALOGUE_REPLY)],
      document: JSON.parse(CATALOGUE_REPLY),
    )
    page = Crig::Driver::Model.new(config.models, transport).call(nil)

    page.models.data.map(&.id).should eq(["gpt-4.1", "text-embedding-3-small"])
    # A page never names a next one: the catalogue is whole.
    page.next.should be_nil
  end

  it "sends GET /models with its credential, and the envelope a caller stamps" do
    config = CopilotConfig.new(Crig::Wire::Secret.from("token"), "https://api.githubcopilot.com")
    encoded = config.models.with_headers({"Copilot-Integration-Id" => "vscode-chat"})
      .encode(nil, Crig::Wire::Mode::Unary)

    encoded.request.method.should eq("GET")
    encoded.request.path.should eq("/models")
    encoded.request.headers["Copilot-Integration-Id"].should eq("vscode-chat")
    encoded.request.headers["Authorization"].should_not be_nil
  end
end
