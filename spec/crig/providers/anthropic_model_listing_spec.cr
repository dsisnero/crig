require "../../spec_helper"

describe Crig::Providers::Anthropic::AnthropicModelLister do
  it "follows and percent-encodes the vendor after_id cursor" do
    requested_paths = [] of String
    http_server = HTTP::Server.new do |context|
      requested_paths << context.request.resource
      context.response.content_type = "application/json"
      case requested_paths.size
      when 1
        context.response.print(%({"data":[{"id":"claude-a","display_name":"Claude A"}],"has_more":true,"last_id":"weird id&x=1"}))
      when 2
        context.response.print(%({"data":[{"id":"claude-b","display_name":"Claude B"}],"has_more":false,"last_id":"claude-b"}))
      else
        context.response.status_code = 500
      end
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Anthropic::Client.new("key", "http://127.0.0.1:#{address.port}")
    models = Crig::Providers::Anthropic::AnthropicModelLister.new(client).list_all

    models.to_a.map(&.id).should eq(["claude-a", "claude-b"])
    requested_paths.should eq(["/v1/models", "/v1/models?after_id=weird+id%26x%3D1"])
    http_server.close
  end

  it "stops after a repeated cursor instead of refetching the same page" do
    requests = 0
    http_server = HTTP::Server.new do |context|
      requests += 1
      context.response.content_type = "application/json"
      context.response.print(%({"data":[{"id":"claude-#{requests}","display_name":"Claude"}],"has_more":true,"last_id":"stuck"}))
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Anthropic::Client.new("key", "http://127.0.0.1:#{address.port}")
    models = Crig::Providers::Anthropic::AnthropicModelLister.new(client).list_all

    models.to_a.map(&.id).should eq(["claude-1", "claude-2"])
    requests.should eq(2)
    http_server.close
  end

  it "returns a malformed has_more page once when it has no usable cursor" do
    requests = 0
    http_server = HTTP::Server.new do |context|
      requests += 1
      context.response.content_type = "application/json"
      context.response.print(%({"data":[{"id":"claude-a","display_name":"Claude A"}],"has_more":true,"last_id":""}))
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Anthropic::Client.new("key", "http://127.0.0.1:#{address.port}")
    models = Crig::Providers::Anthropic::AnthropicModelLister.new(client).list_all

    models.to_a.map(&.id).should eq(["claude-a"])
    requests.should eq(1)
    http_server.close
  end
end
