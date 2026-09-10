require "../../spec_helper"

describe Crig::Providers::Gemini::GeminiModelLister do
  it "uses pageSize first, follows pageToken, and preserves the provider model id" do
    requested_paths = [] of String
    http_server = HTTP::Server.new do |context|
      requested_paths << context.request.resource
      context.response.content_type = "application/json"
      if requested_paths.size == 1
        context.response.print(%({"models":[{"name":"models/gemini-a","baseModelId":"gemini-base-a","displayName":"Gemini A","inputTokenLimit":1024}],"nextPageToken":"weird token&x=1"}))
      else
        context.response.print(%({"models":[{"name":"models/gemini-b","displayName":"Gemini B"}]}))
      end
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Gemini::Client.new("key", "http://127.0.0.1:#{address.port}")
    models = Crig::Providers::Gemini::GeminiModelLister.new(client).list_all

    models.to_a.map(&.id).should eq(["gemini-base-a", "gemini-b"])
    models.to_a.first.context_length.should eq(1024)
    requested_paths.should eq([
      "/v1beta/models?pageSize=1000&key=key",
      "/v1beta/models?pageSize=1000&pageToken=weird+token%26x%3D1&key=key",
    ])
    http_server.close
  end

  it "treats omitted models and an empty next page token as a final empty page" do
    requests = 0
    http_server = HTTP::Server.new do |context|
      requests += 1
      context.response.content_type = "application/json"
      context.response.print(%({"nextPageToken":""}))
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Gemini::Client.new("key", "http://127.0.0.1:#{address.port}")
    Crig::Providers::Gemini::GeminiModelLister.new(client).list_all.empty?.should be_true
    requests.should eq(1)
    http_server.close
  end

  it "rejects a model entry without a usable baseModelId or name" do
    http_server = HTTP::Server.new do |context|
      context.response.content_type = "application/json"
      context.response.print(%({"models":[{"name":"models/","baseModelId":" "}]}))
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Gemini::Client.new("key", "http://127.0.0.1:#{address.port}")
    expect_raises(Crig::Completion::CompletionError, /missing usable baseModelId and name/) do
      Crig::Providers::Gemini::GeminiModelLister.new(client).list_all
    end
    http_server.close
  end
end
