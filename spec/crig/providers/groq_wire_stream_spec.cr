require "../../spec_helper"

# The Groq completion model's streaming path on the configured v0.44 wire: `stream` drives `ChatWire` with Groq's dialect quirks, and
# `WireChoices` presents the wire's events in the legacy choice vocabulary.
# Groq spells streamed thinking `reasoning`, which the shared delta reads; the
# folded turn supplies a terminal record the legacy parser never produced.
private def groq_wire_stream_chat(&handler : JSON::Any -> NamedTuple(content_type: String, body: String))
  server = FakeOpenAIChatServer.new(&handler)
  http_server = server.http_server
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }

  client = Crig::Providers::Groq::Client.new(
    "test-key",
    "http://127.0.0.1:#{address.port}/v1",
  )
  {server, http_server, client}
end

private def groq_wire_stream_prompt : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("stream please")],
  )
end

describe Crig::Providers::Groq::CompletionModel do
  it "streams reasoning and text with the terminal record the reply built" do
    _server, http, client = groq_wire_stream_chat do |_request|
      {
        content_type: "text/event-stream",
        body:         <<-SSE,
data: {"id":"gen-stream","object":"chat.completion.chunk","model":"llama-3.3-70b-versatile","choices":[{"index":0,"delta":{"reasoning":"thinking"}}]}

data: {"id":"gen-stream","object":"chat.completion.chunk","model":"llama-3.3-70b-versatile","choices":[{"index":0,"delta":{"content":"pong"},"finish_reason":"stop"}],"usage":{"prompt_tokens":4,"completion_tokens":1,"total_tokens":5}}

data: [DONE]


SSE
      }
    end

    response = client.completion_model("llama-3.3-70b-versatile").stream(groq_wire_stream_prompt)
    items = [] of Crig::StreamedAssistantContent(Crig::Client::FinalCompletionResponse)
    response.each_item { |item| items << item }

    items.select(&.kind.reasoning_delta?).map(&.reasoning_delta).should eq(["thinking"])
    items.select(&.kind.text?).map(&.text.not_nil!.text).should eq(["pong"])
    response.stream_final.try(&.response_id).should eq("gen-stream")

    final = response.stream_final.not_nil!
    # The stream's `raw` is the `chat.completion` body a unary reply is.
    final.raw["object"].as_s.should eq("chat.completion")
    final.raw["choices"][0]["finish_reason"].as_s.should eq("stop")
    final.usage.input_tokens.should eq(4)
    final.response_id.should eq("gen-stream")
    http.close
  end

  it "assembles a streamed tool call from the wire" do
    _server, http, client = groq_wire_stream_chat do |_request|
      {
        content_type: "text/event-stream",
        body:         <<-SSE,
data: {"id":"gen-tool","choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"id":"call_1","type":"function","function":{"name":"lookup","arguments":"{\\"q\\":"}}]}}]}

data: {"id":"gen-tool","choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"function":{"arguments":"1}"}}]},"finish_reason":"tool_calls"}]}

data: [DONE]


SSE
      }
    end

    response = client.completion_model("llama-3.3-70b-versatile").stream(groq_wire_stream_prompt)
    calls = [] of Crig::Completion::ToolCall
    response.each_item do |item|
      if item.kind.tool_call? && (call = item.tool_call)
        calls << call
      end
    end

    calls.size.should eq(1)
    calls[0].function.name.should eq("lookup")
    calls[0].function.arguments.should eq(JSON.parse(%({"q":1})))
    http.close
  end
end
