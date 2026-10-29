require "../../../../spec_helper"

# The Chat wire over the real socket (upstream `driver::Model` over the bundled
# reqwest transport, #2538): `ChatWire` encodes, `Driver::HttpTransport` frames,
# and `HttpClient::Native` carries the request to a server and back. The
# previous cells use a recording client; these prove the same turn over HTTP.
private def native_chat_wire(
  base_url : String,
) : Crig::Driver::Model(
  Crig::Providers::OpenAI::Wire::Chat::ChatWire,
  Crig::Driver::HttpTransport(Crig::HttpClient::Native),
)
  Crig::Driver::Model.new(
    Crig::Providers::OpenAI::Wire::Chat::ChatWire.new(
      provider: "openai",
      model: "gpt-4.1-nano",
      base_url: "#{base_url}/v1",
      headers: {"Authorization" => "Bearer test-key"},
      request_id_header: "x-request-id",
    ),
    Crig::Driver::HttpTransport.new(Crig::HttpClient::Native.new(base_url)),
  )
end

private def native_chat_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("Reply with exactly the single word: pong")],
    temperature: 0.0,
    max_tokens: 16,
  )
end

private def native_chat_text(response : Crig::Completion::CompletionResponse(JSON::Any)) : String
  response.choice.compact_map { |part| part.kind.text? ? part.text.try(&.text) : nil }.join
end

private def native_whole_reply : String
  %({"id":"chatcmpl-1","object":"chat.completion","model":"gpt-4.1-nano",) +
    %("choices":[{"index":0,"message":{"role":"assistant","content":"pong"},) +
    %("finish_reason":"stop"}],"usage":{"prompt_tokens":3,"completion_tokens":1,"total_tokens":4}})
end

describe "Chat wire over the bundled HTTP client (v0.43)" do
  it "sends the wire's request and folds a whole reply" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.headers["x-request-id"] = "req_1"
      context.response.print(native_whole_reply)
    end
    next unless server

    response = native_chat_wire(server.base_url).call(native_chat_request)

    sent = server.requests.first
    sent.method.should eq("POST")
    sent.path.should eq("/v1/chat/completions")
    sent.headers["Authorization"]?.should eq("Bearer test-key")
    JSON.parse(sent.body)["model"].as_s.should eq("gpt-4.1-nano")

    native_chat_text(response).should eq("pong")
    response.provider.should eq("openai")
    response.provider_request_id.should eq("req_1")
    response.usage.total_tokens.should eq(4)
    server.close
  end

  it "folds the same turn from a streamed reply" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "text/event-stream"
      context.response.headers["x-request-id"] = "req_2"
      context.response.print(
        %(data: {"id":"c1","object":"chat.completion.chunk","model":"gpt-4.1-nano",) +
        %("choices":[{"index":0,"delta":{"role":"assistant","content":"po"}}]}\n\n)
      )
      context.response.flush
      context.response.print(
        %(data: {"id":"c1","object":"chat.completion.chunk","model":"gpt-4.1-nano",) +
        %("choices":[{"index":0,"delta":{"content":"ng"},"finish_reason":"stop"}]}\n\n)
      )
      context.response.print("data: [DONE]\n\n")
    end
    next unless server

    response = native_chat_wire(server.base_url).stream(native_chat_request).finish

    sent = server.requests.first
    sent.headers["Accept"]?.should eq("text/event-stream")
    JSON.parse(sent.body)["stream"].as_bool.should be_true

    native_chat_text(response).should eq("pong")
    response.provider_request_id.should eq("req_2")
    server.close
  end
end
