require "../../../support/anthropic_native"
require "../../../spec_helper"
describe Crig::Providers::Anthropic::Client do
  it "supports anthropic client initialization and builder overrides" do
    client = Crig::Providers::Anthropic::Client.new("dummy-key")
    builder_client = Crig::Providers::Anthropic::Client.builder
      .api_key("dummy-key")
      .anthropic_version("2023-01-01")
      .anthropic_beta("prompt-caching-2024-07-31")
      .anthropic_beta("tools-2024-05-16")
      .build

    client.api_key.token.should eq("dummy-key")
    builder_client.api_key.token.should eq("dummy-key")
    builder_client.anthropic_version.should eq("2023-01-01")
    builder_client.anthropic_betas.should eq(["prompt-caching-2024-07-31", "tools-2024-05-16"])
  end

  it "ports ensures_client_builder_no_annotation" do
    http_client = HTTP::Client.new(URI.parse("http://127.0.0.1"))
    client = Crig::Providers::Anthropic::Client.builder
      .http_client(http_client)
      .api_key("Foo")
      .build

    client.http_client.as(HTTP::Client).should be(http_client)
    client.api_key.token.should eq("Foo")
  end

  it "accepts a custom HttpClientExt transport on the builder" do
    http_client = Crig::HttpClient::MockStreamingClient.new(Bytes["{}".bytes[0]])
    client = Crig::Providers::Anthropic::Client.builder
      .http_client(http_client)
      .api_key("Bar")
      .build

    client.http_client.should be_a(Crig::Providers::Anthropic::Client::WrappedTransport)
    client.api_key.token.should eq("Bar")
  end

  it "emits anthropic auth and version headers from the built client" do
    client = Crig::Providers::Anthropic::Client.builder
      .api_key("dummy-key")
      .anthropic_version("2023-01-01")
      .anthropic_betas(["prompt-caching-2024-07-31", "tools-2024-05-16"])
      .build

    headers = client.default_headers
    headers["x-api-key"].should eq("dummy-key")
    headers["anthropic-version"].should eq("2023-01-01")
    headers["anthropic-beta"].should eq("prompt-caching-2024-07-31,tools-2024-05-16")
  end
end

describe Crig::Providers::Anthropic::CompletionModel do
  it "sanitizes schemas and builds anthropic request payloads" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("What is 2+2?")
      .preamble("You are precise.")
      .max_tokens(64_i64)
      .tool(Crig::Completion::ToolDefinition.new("lookup_weather", "Find the weather", JSON.parse(%({"type":"object","properties":{"city":{"type":"string"}}}))))
      .tool_choice(Crig::Completion::ToolChoice.required)
      .output_schema(JSON.parse(%({
        "title":"math_response",
        "type":"object",
        "properties":{
          "value":{"type":"integer","minimum":1},
          "nested":{"type":"object","properties":{"name":{"type":"string"}}}
        }
      })))
      .additional_params(JSON.parse(%({"metadata":{"user_id":"user-123"}})))
      .build

    payload = ::AnthropicNative.body(Crig::Providers::Anthropic::CLAUDE_SONNET_4_6,
      request,
      true)

    payload["model"].as_s.should eq(Crig::Providers::Anthropic::CLAUDE_SONNET_4_6)
    payload["max_tokens"].as_i64.should eq(64_i64)
    payload["system"].as_a.last["cache_control"]["type"].as_s.should eq("ephemeral")
    payload["messages"].as_a.last["content"].as_a.last["text"].as_s.should eq("What is 2+2?")
    payload["messages"].as_a.last["content"].as_a.last["cache_control"]["type"].as_s.should eq("ephemeral")
    payload["tool_choice"]["type"].as_s.should eq("any")
    payload["tools"].as_a.first["name"].as_s.should eq("lookup_weather")
    payload["tools"].as_a.first["input_schema"]["properties"]["city"]["type"].as_s.should eq("string")
    payload["output_config"]["format"]["schema"]["additionalProperties"].as_bool.should be_false
    payload["output_config"]["format"]["schema"]["required"].as_a.map(&.as_s).sort.should eq(["nested", "value"])
    payload["output_config"]["format"]["schema"]["properties"]["value"]["minimum"]?.should be_nil
    payload["output_config"]["format"]["schema"]["properties"]["nested"]["additionalProperties"].as_bool.should be_false
    payload["metadata"]["user_id"].as_s.should eq("user-123")
  end

  it "posts anthropic completion requests and parses responses" do
    requests = [] of JSON::Any
    http_server = HTTP::Server.new do |context|
      requests << JSON.parse(context.request.body.not_nil!.gets_to_end)
      context.response.content_type = "application/json"
      context.response.print(%({
        "id":"msg_123",
        "type":"message",
        "role":"assistant",
        "model":"claude-3-5-sonnet-latest",
        "content":[{"type":"text","text":"Anthropic answer"}],
        "stop_reason":"end_turn",
        "stop_sequence":null,
        "usage":{"input_tokens":10,"output_tokens":4}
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

    client = Crig::Providers::Anthropic::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    response = client.completion_model(Crig::Providers::Anthropic::CLAUDE_SONNET_4_6)
      .completion(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build)

    response.choice.first.text.not_nil!.text.should eq("Anthropic answer")
    response.usage.input_tokens.should eq(10_i64)
    response.usage.output_tokens.should eq(4_i64)
    response.raw["id"].as_s.should eq("msg_123")
    requests.first["messages"].as_a.first["content"][0]["text"].as_s.should eq("hello")
    requests.first["max_tokens"].as_i64.should eq(128_000_i64)

    http_server.close
  end
end
