require "../../../spec_helper"
describe Crig::Providers::Cohere::Client do
  it "ports the cohere client initialization and embedding helpers" do
    client = Crig::Providers::Cohere::Client.new("dummy-key")
    builder_client = Crig::Providers::Cohere::Client.builder
      .api_key("dummy-key")
      .build

    client.api_key.should eq("dummy-key")
    builder_client.api_key.should eq("dummy-key")
    client.default_headers["authorization"].should eq("Bearer dummy-key")

    english = client.embedding_model(Crig::Providers::Cohere::EMBED_ENGLISH_V3, "search_document")
    english.model.should eq(Crig::Providers::Cohere::EMBED_ENGLISH_V3)
    english.ndims.should eq(1024)
    english.input_type.should eq("search_document")

    custom = client.embedding_model_with_ndims("custom", "search_query", 777)
    custom.ndims.should eq(777)
    custom.input_type.should eq("search_query")
  end

  it "builds cohere embeddings builders with input_type-specific helpers" do
    client = Crig::Providers::Cohere::Client.new("dummy-key")

    builder = client.embeddings(Crig::SimpleDocument, Crig::Providers::Cohere::EMBED_ENGLISH_V3, "search_document")
      .simple_document("doc0", "Hello, world!")
    builder.model.input_type.should eq("search_document")
    builder.model.ndims.should eq(1024)
    builder.documents.map(&.[0].id).should eq(["doc0"])

    custom = client.embeddings_with_ndims("custom-model", "search_query", 333)
      .simple_document("doc1", "Goodbye, world!")
    custom.model.input_type.should eq("search_query")
    custom.model.ndims.should eq(333)
    custom.documents.map(&.[0].id).should eq(["doc1"])
  end

  it "posts cohere embedding requests and parses responses" do
    requests = [] of JSON::Any
    http_server = HTTP::Server.new do |context|
      requests << JSON.parse(context.request.body.not_nil!.gets_to_end)
      context.response.content_type = "application/json"
      context.response.print(%({
        "id":"embed_123",
        "response_type":"embeddings_floats",
        "embeddings":[[0.1,0.2],[0.3,0.4]],
        "texts":["alpha","beta"],
        "meta":{
          "api_version":{"version":"1"},
          "billed_units":{"input_tokens":4,"output_tokens":0,"search_units":1,"classifications":0},
          "warnings":[]
        }
      }))
    end

    begin
      address = http_server.bind_tcp("127.0.0.1", 0)
    rescue ex : Socket::BindError
      ex.to_s.should contain("Operation not permitted")
      http_server.close
      next
    end
    spawn { http_server.listen }

    client = Crig::Providers::Cohere::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    model = client.embedding_model(Crig::Providers::Cohere::EMBED_ENGLISH_V3, "search_document")
    embeddings = model.embed_texts(["alpha", "beta"])

    embeddings.size.should eq(2)
    embeddings[0].document.should eq("alpha")
    embeddings[0].vec.should eq([0.1, 0.2])
    embeddings[1].document.should eq("beta")
    embeddings[1].vec.should eq([0.3, 0.4])
    requests.first["model"].as_s.should eq(Crig::Providers::Cohere::EMBED_ENGLISH_V3)
    requests.first["input_type"].as_s.should eq("search_document")
    requests.first["texts"].as_a.map(&.as_s).should eq(["alpha", "beta"])

    http_server.close
  end
end
