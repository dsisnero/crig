require "../../../spec_helper"

# The pinned non-chat client surface (upstream `client/ollama.rs::embedding` and
# `list_models`): each wire bound to the daemon's own transport, so a host does
# not hand-roll `/api/embed` or `/api/tags`.
private alias EcOllama = Crig::Providers::Ollama

describe "Ollama's embedding and model-listing client" do
  it "embeds through /api/embed on the daemon's transport" do
    reply = %({"model":"all-minilm","embeddings":[[0.5,-0.25],[0.125,0.0]],) +
            %("total_duration":1000,"load_duration":10,"prompt_eval_count":6})
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(reply)
    end
    raise "localhost required" unless server
    begin
      client = EcOllama::Client.from_config(EcOllama::OllamaConfig.new(server.base_url))
      model = client.embedding("all-minilm")

      # The width is the model's published one, and the batch limit is the
      # pinned one.
      model.capabilities.max_documents.should eq(1024)
      model.capabilities.ndims.should eq(384)

      response = model.call(["first", "second"])
      response.embeddings.map { |embedding| {embedding.document, embedding.vec} }.should eq([
        {"first", [0.5, -0.25]},
        {"second", [0.125, 0.0]},
      ])
      response.model.should eq("all-minilm")
      # Ollama counts the prompt it embedded and nothing else.
      response.usage.input_tokens.should eq(6)
      response.usage.total_tokens.should eq(6)

      request = server.requests.first
      request.method.should eq("POST")
      request.path.should eq("/api/embed")
      sent = JSON.parse(request.body)
      sent["model"].as_s.should eq("all-minilm")
      sent["input"].as_a.map(&.as_s).should eq(["first", "second"])
    ensure
      server.close
    end
  end

  it "sends the daemon's credential only when one was configured" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(%({"model":"all-minilm","embeddings":[[0.5]]}))
    end
    raise "localhost required" unless server
    begin
      EcOllama::Client.from_config(EcOllama::OllamaConfig.new(server.base_url))
        .embedding("all-minilm").call(["first"])
      server.requests.last.headers.has_key?("Authorization").should be_false

      EcOllama::Client.from_config(EcOllama::OllamaConfig.new(server.base_url, "proxy-key"))
        .embedding("all-minilm").call(["first"])
      server.requests.last.headers["Authorization"].should eq("Bearer proxy-key")
    ensure
      server.close
    end
  end

  it "lists the daemon's models through /api/tags" do
    reply = <<-JSON
      {"models":[
        {"name":"All MiniLM","model":"all-minilm:latest",
         "modified_at":"2026-06-19T17:15:40.188240254-07:00","size":45960996},
        {"name":"qwen3:4b","model":"qwen3:4b",
         "modified_at":"2026-06-19T16:26:52.429441648-07:00","size":2497293931}
      ]}
      JSON
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(reply)
    end
    raise "localhost required" unless server
    begin
      models = EcOllama::Client.from_config(EcOllama::OllamaConfig.new(server.base_url)).list_models

      # The identifier a request addresses is the reply's `model`; `name` is the
      # display tag the daemon chose.
      models.data.map(&.id).should eq(["all-minilm:latest", "qwen3:4b"])
      models.data.map(&.name).should eq(["All MiniLM", "qwen3:4b"])
      server.requests.last.method.should eq("GET")
      server.requests.last.path.should eq("/api/tags")
    ensure
      server.close
    end
  end
end
