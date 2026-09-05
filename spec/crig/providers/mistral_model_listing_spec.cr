require "../../spec_helper"

describe Crig::Providers::Mistral::MistralModelLister do
  it "maps Mistral-specific listing fields" do
    http_server = HTTP::Server.new do |context|
      context.request.path.should eq("/v1/models")
      context.response.content_type = "application/json"
      context.response.print(%({"data":[{
        "id":"mistral-small-latest","name":"mistral-small-2603",
        "description":"Mistral Small 4.","created":1786767624,
        "owned_by":"mistralai","max_context_length":262144,"type":"base"
      }]}))
    end

    begin
      address = http_server.bind_tcp("127.0.0.1", 0)
    rescue ex : Socket::BindError
      ex.to_s.should contain("Operation not permitted")
      http_server.close
      next
    end
    spawn { http_server.listen }

    client = Crig::Providers::Mistral::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    model = Crig::Providers::Mistral::MistralModelLister.new(client).list_all.data.first

    model.id.should eq("mistral-small-latest")
    model.name.should eq("mistral-small-2603")
    model.description.should eq("Mistral Small 4.")
    model.context_length.should eq(262144)
    model.type.should eq("base")
    model.owned_by.should eq("mistralai")
    model.created_at.should eq(1786767624_i64)
    http_server.close
  end

  it "accepts a minimal Mistral listing entry" do
    http_server = HTTP::Server.new do |context|
      context.response.content_type = "application/json"
      context.response.print(%({"data":[{"id":"mistral-embed"}]}))
    end

    begin
      address = http_server.bind_tcp("127.0.0.1", 0)
    rescue ex : Socket::BindError
      ex.to_s.should contain("Operation not permitted")
      http_server.close
      next
    end
    spawn { http_server.listen }

    client = Crig::Providers::Mistral::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    model = Crig::Providers::Mistral::MistralModelLister.new(client).list_all.data.first

    model.id.should eq("mistral-embed")
    model.context_length.should be_nil
    model.description.should be_nil
    http_server.close
  end
end
