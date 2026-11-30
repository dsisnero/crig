require "../../spec_helper"

# Both Hyperbolic modes use the shared native-history wire. Unsupported tool
# exchanges become display text during preparation, the pinned body rewrite is
# a no-op, and a stream ends with the folded terminal record.
private def hyperbolic_wire_chat(&handler : JSON::Any -> NamedTuple(content_type: String, body: String))
  server = FakeOpenAIChatServer.new(&handler)
  http_server = server.http_server
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }

  client = Crig::Providers::Hyperbolic::Client.new(
    "test-key",
    "http://127.0.0.1:#{address.port}",
  )
  {server, http_server, client}
end

private def hyperbolic_wire_tool_history : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [
      Crig::Completion::Message.user("look it up"),
      Crig::Completion::Message.new(
        Crig::Completion::Message::Role::Assistant,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
          Crig::Completion::AssistantContent.tool_call("call_1", "lookup", JSON.parse(%({"q":1})))
            .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        ]),
      ),
      Crig::Completion::Message.tool_result("call_1", "the answer"),
      Crig::Completion::Message.user("thanks"),
    ],
    tools: [
      Crig::Completion::ToolDefinition.new("lookup", "a tool", JSON.parse(%({"type":"object","properties":{}}))),
    ],
  )
end

describe Crig::Providers::Hyperbolic::CompletionModel do
  it "projects the tool exchange as exact text and advertises no tools" do
    server, http, client = hyperbolic_wire_chat do |_request|
      {
        content_type: "application/json",
        body:         %({
          "id":"hyp_1","model":"meta-llama/Meta-Llama-3.1-70B-Instruct","object":"chat.completion","created":1,
          "choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":"plain answer"}}],
          "usage":{"prompt_tokens":3,"completion_tokens":2,"total_tokens":5}
        }),
      }
    end

    response = client.completion_model("meta-llama/Meta-Llama-3.1-70B-Instruct")
      .completion(hyperbolic_wire_tool_history)

    posted = server.requests.first
    roles = posted["messages"].as_a.map { |message| message["role"].as_s }
    roles.should_not contain("tool")
    roles.should eq(["user", "assistant", "user"])
    posted["messages"].should eq(JSON.parse(%([
      {"role":"user","content":"look it up"},
      {"role":"assistant","content":"[called tool lookup with {\\"q\\":1}]"},
      {"role":"user","content":[{"type":"text","text":"[tool call_1 result] the answer"},{"type":"text","text":"thanks"}]}
    ])))
    posted.as_h.has_key?("tools").should be_false
    response.choice.first.text.not_nil!.text.should eq("plain answer")
    response.provider.should eq("hyperbolic")
    response.raw_response["choices"].as_a.first["finish_reason"].as_s.should eq("stop")
    http.close
  end

  it "streams text with the terminal record the reply built" do
    server, http, client = hyperbolic_wire_chat do |_request|
      {
        content_type: "text/event-stream",
        body:         <<-SSE,
data: {"id":"hyp-stream","model":"m","object":"chat.completion.chunk","choices":[{"index":0,"delta":{"content":"hello "}}]}

data: {"id":"hyp-stream","model":"m","object":"chat.completion.chunk","choices":[{"index":0,"delta":{"content":"world"},"finish_reason":"stop"}],"usage":{"prompt_tokens":2,"completion_tokens":2,"total_tokens":4}}

data: [DONE]


SSE
      }
    end

    response = client.completion_model("m").stream(hyperbolic_wire_tool_history)
    items = [] of Crig::StreamedAssistantContent(Crig::Client::FinalCompletionResponse)
    response.each_item { |item| items << item }

    items.select(&.kind.text?).map(&.text.not_nil!.text).should eq(["hello ", "world"])
    response.stream_final.try(&.response_id).should eq("hyp-stream")
    final = response.stream_final.not_nil!
    # The stream's `raw` is the `chat.completion` body a unary reply is.
    final.raw["object"].as_s.should eq("chat.completion")
    final.usage.total_tokens.should eq(4)
    server.requests.first.as_h.has_key?("tools").should be_false
    http.close
  end
end
