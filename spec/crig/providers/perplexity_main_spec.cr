require "../../spec_helper"

describe "Perplexity's model identifiers" do
  it "names the sonar models" do
    Crig::Providers::Perplexity::SONAR.should eq("sonar")
    Crig::Providers::Perplexity::SONAR_PRO.should eq("sonar_pro")
  end
end

describe Crig::Providers::Perplexity::Client do
  it "supports rust-shaped client initialization" do
    client = Crig::Providers::Perplexity::Client.new("dummy-key")
    builder_client = Crig::Providers::Perplexity::Client.builder
      .api_key("dummy-key")
      .build

    client.api_key.token.should eq("dummy-key")
    builder_client.api_key.token.should eq("dummy-key")
  end

  it "posts perplexity chat completions requests and parses the returned response" do
    server = FakeOpenAIChatServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({
          "id":"pplx_1",
          "model":"sonar",
          "object":"chat.completion",
          "created":1,
          "choices":[{
            "index":0,
            "finish_reason":"stop",
            "message":{"role":"assistant","content":"perplexity answer"},
            "delta":{"role":"assistant","content":"perplexity answer"}
          }],
          "usage":{"prompt_tokens":2,"completion_tokens":1,"total_tokens":3}
        }),
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Perplexity::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    response = client.completion_model(Crig::Providers::Perplexity::SONAR)
      .completion(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build)

    response.choice.first.text.not_nil!.text.should eq("perplexity answer")
    response.usage.total_tokens.should eq(3)
    posted = server.requests.first
    posted["model"].as_s.should eq(Crig::Providers::Perplexity::SONAR)
    posted["messages"].as_a.first["role"].as_s.should eq("user")
    # The wire omits the mode on a unary body; only a stream asks for one.
    posted.as_h.has_key?("stream").should be_false

    http_server.close
  end

  it "parses perplexity streaming text deltas" do
    server = FakeOpenAIChatServer.new do |_request|
      {
        content_type: "text/event-stream",
        body:         <<-SSE,
data: {"id":"pplx-stream","model":"sonar","choices":[{"index":0,"delta":{"role":"assistant","content":"hello "}}]}

data: {"id":"pplx-stream","model":"sonar","choices":[{"index":0,"delta":{"role":"assistant","content":"world"},"finish_reason":"stop"}],"usage":{"prompt_tokens":2,"completion_tokens":2,"total_tokens":4}}

data: [DONE]


SSE
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Perplexity::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    response = client.completion_model(Crig::Providers::Perplexity::SONAR_PRO)
      .stream(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build)

    items = [] of Crig::Streaming::Item(Crig::Streaming::StreamEvent)
    response.each_item { |item| items << item }

    items.compact_map(&.event).select(&.event.text?).map(&.text).should eq(["hello ", "world"])
    items.last.event.try(&.event.end?).should be_true
    response.finish.response_id.should eq("pplx-stream")

    http_server.close
  end
end
