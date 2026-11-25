require "../../../spec_helper"

# The Chat completion model's streaming path on the v0.43 wire (upstream
# #2538): `stream` drives `ChatWire` + `Driver::Model`, and the wire's
# `StreamEvent` sequence is bridged into the `RawStreamingChoice` vocabulary
# the agent consumes. The terminal record the chunks built is what the stream
# final carries, and the chunk's id still reaches the caller as the message id.
private def wire_stream_chat(&handler : JSON::Any -> NamedTuple(content_type: String, body: String))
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

private def wire_stream_prompt : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("stream please")],
  )
end

describe Crig::Providers::OpenAI::CompletionModel do
  it "streams text through the wire and carries the terminal record" do
    _server, http, client = wire_stream_chat do |_request|
      {
        content_type: "text/event-stream",
        body:         <<-SSE,
data: {"id":"chatcmpl-stream","object":"chat.completion.chunk","model":"gpt-4o","service_tier":"default","choices":[{"index":0,"delta":{"content":"po"}}]}

data: {"id":"chatcmpl-stream","object":"chat.completion.chunk","model":"gpt-4o","service_tier":"default","choices":[{"index":0,"delta":{"content":"ng"},"finish_reason":"stop"}],"usage":{"prompt_tokens":3,"completion_tokens":1,"total_tokens":4}}

data: [DONE]

SSE
      }
    end

    response = client.completion_model("gpt-4o").stream(wire_stream_prompt)
    items = [] of Crig::StreamedAssistantContent(Crig::Client::FinalCompletionResponse)
    response.each_item { |item| items << item }

    items.select(&.kind.text?).map(&.text.not_nil!.text).should eq(["po", "ng"])
    response.message_id.should eq("chatcmpl-stream")

    final = response.stream_final.not_nil!
    # The stream's `raw` is the `chat.completion` body a unary reply is.
    final.raw["object"].as_s.should eq("chat.completion")
    final.raw["choices"][0]["finish_reason"].as_s.should eq("stop")
    final.raw["choices"][0]["message"]["content"].as_s.should eq("pong")
    final.raw["service_tier"].as_s.should eq("default")
    final.usage.input_tokens.should eq(3)
    final.response_id.should eq("chatcmpl-stream")
    http.close
  end

  it "assembles a streamed tool call from the wire" do
    _server, http, client = wire_stream_chat do |_request|
      {
        content_type: "text/event-stream",
        body:         <<-SSE,
data: {"id":"chatcmpl-tool","choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"id":"call_1","type":"function","function":{"name":"lookup","arguments":"{\\"q\\":"}}]}}]}

data: {"id":"chatcmpl-tool","choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"function":{"arguments":"1}"}}]},"finish_reason":"tool_calls"}]}

data: [DONE]

SSE
      }
    end

    response = client.completion_model("gpt-4o").stream(wire_stream_prompt)
    calls = [] of Crig::Completion::ToolCall
    response.each_item do |item|
      if item.kind.tool_call? && (call = item.tool_call)
        calls << call
      end
    end

    calls.size.should eq(1)
    calls[0].id.should eq("call_1")
    calls[0].function.name.should eq("lookup")
    calls[0].function.arguments.should eq(JSON.parse(%({"q":1})))
    http.close
  end
end
