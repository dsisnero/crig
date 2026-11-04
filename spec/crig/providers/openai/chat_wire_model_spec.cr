require "../../../spec_helper"

# The Chat completion model driving the v0.43 wire (upstream #2538): the
# unary `completion` sends through `ChatWire` + `Driver::Model`, so one turn
# normalizes the way the stream of the same turn does — including the hidden
# reasoning the legacy unary conversion dropped — and a refusal keeps the
# reply's status, body and headers.
private def wire_model_chat(
  &handler : JSON::Any -> NamedTuple(content_type: String, body: String)
)
  server = FakeOpenAIChatServer.new(&handler)
  http_server = server.http_server
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }

  client = Crig::Providers::OpenAI::CompletionsClient.new(
    "test-key",
    "http://127.0.0.1:#{address.port}/v1",
  )
  {server, http_server, client}
end

private def wire_model_prompt : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("think first")],
  )
end

private def wire_model_reply(reasoning : String? = nil, content : String? = "the answer") : String
  message = {"role" => JSON::Any.new("assistant")}
  message["content"] = JSON::Any.new(content) if content
  message["reasoning_content"] = JSON::Any.new(reasoning) if reasoning
  %({
    "id":"chatcmpl-1","object":"chat.completion","created":1,"model":"gpt-4o",
    "choices":[{"index":0,"finish_reason":"stop","message":#{JSON::Any.new(message).to_json}}],
    "usage":{"prompt_tokens":3,"completion_tokens":2,"total_tokens":5}
  })
end

describe Crig::Providers::OpenAI::CompletionModel do
  it "keeps the hidden reasoning a unary reply carries" do
    server, http, client = wire_model_chat do |_request|
      {content_type: "application/json", body: wire_model_reply(reasoning: "private chain")}
    end

    response = client.completion_model("gpt-4o").completion(wire_model_prompt)
    reasoning = response.choice.find(&.kind.reasoning?)

    reasoning.should_not be_nil
    reasoning.not_nil!.reasoning.not_nil!.display_text.should eq("private chain")
    response.choice.any?(&.kind.text?).should be_true
    http.close
    server.requests.size.should eq(1)
  end

  it "records the provider body as the reply's raw document" do
    _server, http, client = wire_model_chat do |_request|
      {content_type: "application/json", body: wire_model_reply}
    end

    response = client.completion_model("gpt-4o").completion(wire_model_prompt)

    response.raw_response["choices"].as_a.first["finish_reason"].as_s.should eq("stop")
    response.usage.input_tokens.should eq(3)
    response.provider.should eq("openai")
    http.close
  end

  it "keeps a refused reply's status, body and headers" do
    server = LocalSpecServer.start do |context|
      context.response.status_code = 429
      context.response.headers["retry-after"] = "7"
      context.response.print(%({"error":{"message":"rate limited"}}))
    end
    pending "the sandbox forbids binding a loopback socket" unless server
    server = server.not_nil!

    client = Crig::Providers::OpenAI::CompletionsClient.new("test-key", "#{server.base_url}/v1")
    error = expect_raises(Crig::ProviderError) do
      client.completion_model("gpt-4o").completion(wire_model_prompt)
    end

    error.kind.should eq(Crig::ErrorKind::ProviderResponse)
    error.provider_response_status.should eq(429)
    error.provider_response_headers.try(&.["retry-after"]?).should eq("7")
    server.close
  end
end
