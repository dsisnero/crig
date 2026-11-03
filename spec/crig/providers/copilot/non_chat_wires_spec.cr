require "../../../spec_helper"

# Copilot's non-chat routes on the v0.43 wires (upstream
# `providers/copilot/wire.rs`, #2538): its embeddings are the shared embeddings
# wire pointed at Copilot, and its catalogue is a wire of its own because the
# reply names the vendor behind each model and nests the modality under
# `capabilities.type`. Both carry the editor envelope the API answers a 400
# to when it is missing.
private COPILOT_TOKEN = "tid=copilot-session-token"

private def copilot_non_chat_client(base_url : String = Crig::Providers::Copilot::GITHUB_COPILOT_API_BASE_URL) : Crig::Providers::Copilot::Client
  Crig::Providers::Copilot::Client.new(COPILOT_TOKEN, base_url)
end

# A server that records what the production transport sent, so a cell can
# assert the envelope on the wire rather than in the encoding.
private class CopilotNonChatServer
  record Request,
    method : String,
    path : String,
    headers : HTTP::Headers,
    body : String?

  getter requests : Array(Request)

  def initialize(&@handler : String -> String)
    @requests = [] of Request
  end

  def http_server : HTTP::Server
    HTTP::Server.new do |context|
      @requests << Request.new(
        context.request.method,
        context.request.path,
        context.request.headers,
        context.request.body.try(&.gets_to_end),
      )
      context.response.content_type = "application/json"
      context.response.print(@handler.call(context.request.path))
    end
  end
end

private def copilot_catalogue_reply : String
  %({"data":[{"id":"claude-opus-4.7","name":"Claude Opus 4.7",) +
    %("vendor":"Anthropic","capabilities":{"type":"chat"},) +
    %("model_picker_enabled":true},) +
    %({"id":"text-embedding-3-small","name":"Embedding V3 small",) +
    %("vendor":"Azure OpenAI","capabilities":{"type":"embeddings"}}]})
end

private def copilot_embeddings_reply : String
  %({"object":"list","model":"text-embedding-3-small",) +
    %("data":[{"object":"embedding","embedding":[0.1,0.2],"index":0}],) +
    %("usage":{"prompt_tokens":2,"total_tokens":2}})
end

describe "Copilot non-chat routes on the v0.43 wires" do
  it "folds the recorded embeddings reply through the embeddings wire" do
    documents = [
      "Rust values memory safety and predictable performance.",
      "Streaming responses arrive incrementally instead of all at once.",
      "Embeddings turn text into numeric vectors for similarity search.",
    ]

    response = Crig::Cassette.replay("copilot/embeddings/embeddings_smoke") do |_client, recording|
      wire = copilot_non_chat_client.config.embedding(
        Crig::Providers::Copilot::TEXT_EMBEDDING_3_SMALL
      )
      # The width and the batch limit come from the dialect's model table, not
      # from a constant on the client.
      wire.describe.capabilities.ndims.should eq(1536)
      wire.describe.capabilities.max_documents.should eq(1024)

      model = Crig::Driver::Model.new(
        wire,
        Crig::Driver::HttpTransport.new(Crig::Cassette::ReplayClient.new(recording)),
      )
      folded = model.call(documents)
      recording.verify!
      folded
    end

    response.provider.should eq("copilot")
    response.embeddings.size.should eq(documents.size)
    response.embeddings.first.document.should eq(documents.first)
    response.embeddings.first.vec.should_not be_empty
    response.usage.input_tokens.should eq(31)
  end

  it "sends the width the model resolves to, and none to the legacy Ada model" do
    client = copilot_non_chat_client

    body = JSON.parse(
      String.new(
        client.config.embedding(Crig::Providers::Copilot::TEXT_EMBEDDING_3_SMALL)
          .encode(["one"], Crig::Wire::Mode::Unary).body.bytes || raise "bytes"
      )
    )
    body["dimensions"].as_i.should eq(1536)
    body["model"].as_s.should eq("text-embedding-3-small")

    # The legacy Ada model accepts no width at all.
    ada = JSON.parse(
      String.new(
        client.config.embedding(Crig::Providers::Copilot::TEXT_EMBEDDING_ADA_002)
          .encode(["one"], Crig::Wire::Mode::Unary).body.bytes || raise "bytes"
      )
    )
    ada["dimensions"]?.should be_nil
  end

  it "stamps the editor envelope onto the embeddings route" do
    client = copilot_non_chat_client
    wire = client.config.embedding(Crig::Providers::Copilot::TEXT_EMBEDDING_3_SMALL)
      .with_headers(client.identity_headers)
    encoded = wire.encode(["one"], Crig::Wire::Mode::Unary)
    request = encoded.request

    request.path.should eq("/embeddings")
    request.headers["Authorization"].should eq("Bearer #{COPILOT_TOKEN}")
    request.headers["copilot-integration-id"].should eq("vscode-chat")
    request.headers["editor-version"].should eq(Crig::Providers::Copilot::EDITOR_VERSION)
    request.headers["openai-intent"].should eq("conversation-panel")
    request.headers["x-initiator"].should eq("user")
    # The shared wire's credential header is replaced, not duplicated.
    request.headers.get("Authorization").size.should eq(1)
  end

  it "embeds through the production transport with the envelope" do
    server = CopilotNonChatServer.new { |_path| copilot_embeddings_reply }
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = copilot_non_chat_client("http://127.0.0.1:#{address.port}/")
    model = client.embedding_model(Crig::Providers::Copilot::TEXT_EMBEDDING_3_SMALL)

    model.max_documents.should eq(1024)
    model.ndims.should eq(1536)
    response = model.embed_texts_with_usage(["hello"])

    # The operation's fold pairs the vectors with the inputs the request sent,
    # and the driver writes its facts on the response.
    response.provider.should eq("copilot")
    response.model.should eq("text-embedding-3-small")
    response.embeddings.first.document.should eq("hello")
    response.embeddings.first.vec.should eq([0.1, 0.2])

    posted = server.requests.first
    posted.method.should eq("POST")
    posted.path.should eq("/embeddings")
    posted.headers["Authorization"].should eq("Bearer #{COPILOT_TOKEN}")
    posted.headers["copilot-integration-id"].should eq("vscode-chat")
    posted.headers["openai-intent"].should eq("conversation-panel")
    body = JSON.parse(posted.body || raise "a body")
    body["model"].as_s.should eq("text-embedding-3-small")
    body["dimensions"].as_i.should eq(1536)

    http_server.close
  end

  it "folds the recorded catalogue with the vendor and the modality" do
    models = Crig::Cassette.replay("copilot/models/list_models_smoke") do |_client, recording|
      model = Crig::Driver::Model.new(
        copilot_non_chat_client.models_wire,
        Crig::Driver::HttpTransport.new(Crig::Cassette::ReplayClient.new(recording)),
      )
      listed = model.list
      recording.verify!
      listed
    end

    opus = models.find { |model| model.id == "claude-opus-4.7" } ||
           raise "the recorded catalogue names claude-opus-4.7"
    # `vendor` is the catalogue's `owned_by`, and the modality is nested under
    # `capabilities.type` — the reason this route needs a decoder of its own.
    opus.name.should eq("Claude Opus 4.7")
    opus.owned_by.should eq("Anthropic")
    opus.type.should eq("chat")

    embedding = models.find { |model| model.id == "text-embedding-3-small" } ||
                raise "the recorded catalogue names text-embedding-3-small"
    embedding.type.should eq("embeddings")
  end

  it "lists the catalogue through the production transport with the envelope" do
    server = CopilotNonChatServer.new { |_path| copilot_catalogue_reply }
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = copilot_non_chat_client("http://127.0.0.1:#{address.port}/")
    models = Crig::Providers::Copilot::CopilotModelLister.new(client).list_all

    models.size.should eq(2)
    opus = models.first
    opus.id.should eq("claude-opus-4.7")
    opus.name.should eq("Claude Opus 4.7")
    opus.owned_by.should eq("Anthropic")
    opus.type.should eq("chat")

    requested = server.requests.first
    requested.method.should eq("GET")
    requested.path.should eq("/models")
    requested.headers["Authorization"].should eq("Bearer #{COPILOT_TOKEN}")
    requested.headers["copilot-integration-id"].should eq("vscode-chat")
    requested.headers["x-initiator"].should eq("user")
    server.requests.size.should eq(1)

    http_server.close
  end
end
