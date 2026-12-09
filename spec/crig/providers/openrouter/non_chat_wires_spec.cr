require "../../../spec_helper"

# OpenRouter's non-chat routes ride the v0.43 wires (upstream
# `providers/openai/wire/modality.rs` over the OPENROUTER dialect, #2538): the
# embeddings and catalogue requests are encoded by the wires, folded by the
# operations, and the client's own identity headers travel with them.
private class OpenRouterNonChatServer
  record Request,
    method : String,
    path : String,
    headers : HTTP::Headers,
    body : JSON::Any?

  getter requests : Array(Request)

  def initialize(&@handler : String -> NamedTuple(content_type: String, body: String))
    @requests = [] of Request
  end

  def http_server : HTTP::Server
    HTTP::Server.new do |context|
      body = context.request.body.try(&.gets_to_end)
      @requests << Request.new(
        method: context.request.method,
        path: context.request.path,
        headers: context.request.headers,
        body: body.try { |text| text.empty? ? nil : JSON.parse(text) },
      )

      response = @handler.call(context.request.path)
      context.response.content_type = response[:content_type]
      context.response.print(response[:body])
    end
  end
end

private def openrouter_embedding_client(base_url : String) : Crig::Providers::OpenRouter::Client
  Crig::Providers::OpenRouter::Client.new(
    Crig::BearerAuth.new("sk-or-test"),
    base_url,
    app_title: "crig",
    app_url: "https://crig.invalid",
    app_categories: ["cli-agent"],
  )
end

describe "OpenRouter non-chat routes on the v0.43 wires" do
  it "embeds through the embeddings wire, with the client's identity" do
    server = OpenRouterNonChatServer.new do |_path|
      {
        content_type: "application/json",
        body:         %({"object":"list","model":"openrouter/embed",) +
          %("data":[{"object":"embedding","embedding":[0.1,0.2],"index":0}],) +
          %("usage":{"prompt_tokens":2,"total_tokens":2}}),
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = openrouter_embedding_client("http://127.0.0.1:#{address.port}/api/v1")
    wire = client.config.embedding("openrouter/embed", 2)
      .with_encoding_format(Crig::Providers::OpenAI::EncodingFormat::Float)
      .with_user("user-1")
      .with_headers(client.identity_headers)
    model = Crig::Driver::Model.new(
      wire,
      Crig::Driver::HttpTransport.new(Crig::HttpClient::Native.new(Crig::HttpClient.origin(client.base_url))),
    )

    response = model.call(["hello"])

    # The operation's fold pairs the vectors with the inputs the request sent.
    response.embeddings.first.document.should eq("hello")
    response.embeddings.first.vec.should eq([0.1, 0.2])
    # The driver's facts, which the client-built response never carried.
    response.provider.should eq("openrouter")
    response.model.should eq("openrouter/embed")
    response.usage.input_tokens.should eq(2)

    posted = server.requests.first
    posted.method.should eq("POST")
    posted.path.should eq("/api/v1/embeddings")
    posted.headers["Authorization"].should eq("Bearer sk-or-test")
    # The client's app identity travels with the wire's request.
    posted.headers["X-OpenRouter-Title"].should eq("crig")
    posted.headers["HTTP-Referer"].should eq("https://crig.invalid")
    posted.headers["X-OpenRouter-Categories"].should eq("cli-agent")
    body = posted.body.not_nil!
    body["model"].as_s.should eq("openrouter/embed")
    body["input"].as_a.map(&.as_s).should eq(["hello"])
    body["dimensions"].as_i.should eq(2)
    body["encoding_format"].as_s.should eq("float")
    body["user"].as_s.should eq("user-1")

    http_server.close
  end

  it "reports no usage for the dialect that guarantees none" do
    server = OpenRouterNonChatServer.new do |_path|
      {
        content_type: "application/json",
        body:         %({"object":"list","model":"openrouter/embed",) +
          %("data":[{"object":"embedding","embedding":[0.1],"index":0}]}),
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = openrouter_embedding_client("http://127.0.0.1:#{address.port}/api/v1")
    model = client.embedding("openrouter/embed")

    # OpenRouter's quirks state `requires_usage: false`, so this is not a
    # failure the way it is on OpenAI.
    response = model.call(["hello"])

    response.usage.is_reported?.should be_false
    model.capabilities.max_documents.should eq(1024)

    http_server.close
  end

  it "lists the catalogue through the models wire" do
    server = OpenRouterNonChatServer.new do |_path|
      {
        content_type: "application/json",
        body:         %({"data":[{"id":"openrouter/auto","name":"Auto",) +
          %("description":"picks a model","context_window":200000,) +
          %("top_provider":{"max_completion_tokens":8192}}]}),
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = openrouter_embedding_client("http://127.0.0.1:#{address.port}/api/v1")
    models = Crig::Providers::OpenRouter::OpenRouterModelLister.new(client).list_all

    models.size.should eq(1)
    model = models.first
    model.id.should eq("openrouter/auto")
    model.name.should eq("Auto")
    model.description.should eq("picks a model")
    # `context_window` and `top_provider` are the catalogue's richer spellings.
    model.context_length.should eq(200000)
    model.max_output_tokens.should eq(8192)

    requested = server.requests.first
    requested.method.should eq("GET")
    requested.path.should eq("/api/v1/models")
    requested.headers["Authorization"].should eq("Bearer sk-or-test")
    requested.headers["X-OpenRouter-Title"].should eq("crig")
    server.requests.size.should eq(1)

    http_server.close
  end

  it "refuses a base64 encoding before the request is sent" do
    server = OpenRouterNonChatServer.new do |_path|
      {content_type: "application/json", body: %({"data":[]})}
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = openrouter_embedding_client("http://127.0.0.1:#{address.port}/api/v1")
    wire = client.config.embedding("openrouter/embed", 0)
      .with_encoding_format(Crig::Providers::OpenAI::EncodingFormat::Base64)
    model = Crig::Driver::Model.new(
      wire,
      Crig::Driver::HttpTransport.new(Crig::HttpClient::Native.new(Crig::HttpClient.origin(client.base_url))),
    )

    error = expect_raises(Crig::ProviderError) do
      model.call(["hello"])
    end
    error.kind.should eq(Crig::ErrorKind::Request)
    error.message.to_s.should contain("base64")
    server.requests.should be_empty

    http_server.close
  end
end
