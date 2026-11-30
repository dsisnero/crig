require "../../spec_helper"

# The Doubleword completion model on the v0.43 wire (upstream #2538): both
# modes drive `ChatWire` with Doubleword's dialect quirks. Upstream spells the
# provider as `openai_vendor!(openai::wire::DOUBLEWORD, …)`, whose only
# deviation from the baseline is the untrustworthy reasoning count
# (`reliable_reasoning_count: false`, upstream #2631), so a tool turn and a
# forced tool choice reach the endpoint the way the shared wire spells them
# instead of being refused locally, and a stream ends with the folded terminal
# record and the chunk id.
private def doubleword_wire_chat(&handler : JSON::Any -> NamedTuple(content_type: String, body: String))
  server = FakeOpenAIChatServer.new(&handler)
  http_server = server.http_server
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }

  client = Crig::Providers::Doubleword::Client.new(
    "test-key",
    "http://127.0.0.1:#{address.port}/v1",
  )
  {server, http_server, client}
end

private def doubleword_wire_tool_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("use the tool")],
    tools: [
      Crig::Completion::ToolDefinition.new(
        "alpha",
        "Alpha tool",
        JSON.parse(%({"type":"object","properties":{},"required":[]})),
      ),
    ],
    tool_choice: Crig::Completion::ToolChoice.specific(["alpha"]),
  )
end

describe Crig::Providers::Doubleword::CompletionModel do
  it "posts the shared body and forces one specific tool" do
    server, http, client = doubleword_wire_chat do |_request|
      {
        content_type: "application/json",
        body:         %({
          "id":"dw_1","object":"chat.completion","created":1,"model":"Qwen/Qwen3.5-9B",
          "choices":[{"index":0,"finish_reason":"tool_calls","message":{
            "role":"assistant","tool_calls":[{"id":"call_1","type":"function",
              "function":{"name":"alpha","arguments":"{}"}}]
          }}],
          "usage":{"prompt_tokens":3,"completion_tokens":2,"total_tokens":5}
        }),
      }
    end

    response = client.completion_model(Crig::Providers::Doubleword::QWEN3_5_9B)
      .completion(doubleword_wire_tool_request)

    posted = server.requests.first
    posted["model"].as_s.should eq("Qwen/Qwen3.5-9B")
    posted["messages"][0]["role"].as_s.should eq("user")
    posted["messages"][0]["content"].as_s.should eq("use the tool")
    posted["tools"][0]["type"].as_s.should eq("function")
    posted["tools"][0]["function"]["name"].as_s.should eq("alpha")
    posted["tool_choice"]["type"].as_s.should eq("function")
    posted["tool_choice"]["function"]["name"].as_s.should eq("alpha")
    # A unary body carries no `stream` key, as the wire sends it.
    posted.as_h.has_key?("stream").should be_false

    response.provider.should eq("doubleword")
    response.raw_response["choices"].as_a.first["finish_reason"].as_s.should eq("tool_calls")
    http.close
  end

  it "leaves the untrustworthy reasoning count out of a unary usage" do
    _server, http, client = doubleword_wire_chat do |_request|
      {
        content_type: "application/json",
        body:         %({
          "id":"dw_2","object":"chat.completion","created":1,"model":"Qwen/Qwen3.5-9B",
          "choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":"ok"}}],
          "usage":{"prompt_tokens":10,"completion_tokens":5,"total_tokens":15,
            "completion_tokens_details":{"reasoning_tokens":50}}
        }),
      }
    end

    response = client.completion_model(Crig::Providers::Doubleword::QWEN3_5_9B)
      .completion(Crig::Completion::Request::CompletionRequest.new(
        chat_history: [Crig::Completion::Message.user("hi")],
      ))

    response.usage.input_tokens.should eq(10)
    response.usage.output_tokens.should eq(5)
    response.usage.reasoning_tokens.should be_nil
    http.close
  end

  it "streams text with the terminal record the reply built" do
    server, http, client = doubleword_wire_chat do |_request|
      {
        content_type: "text/event-stream",
        body:         <<-SSE,
data: {"id":"dw-stream","model":"Qwen/Qwen3.5-9B","object":"chat.completion.chunk","choices":[{"index":0,"delta":{"content":"hello "}}]}

data: {"id":"dw-stream","model":"Qwen/Qwen3.5-9B","object":"chat.completion.chunk","choices":[{"index":0,"delta":{"content":"world"},"finish_reason":"stop"}],"usage":{"prompt_tokens":2,"completion_tokens":2,"total_tokens":4,"completion_tokens_details":{"reasoning_tokens":40}}}

data: [DONE]


SSE
      }
    end

    response = client.completion_model(Crig::Providers::Doubleword::QWEN3_5_9B)
      .stream(doubleword_wire_tool_request)
    items = [] of Crig::StreamedAssistantContent(Crig::Client::FinalCompletionResponse)
    response.each_item { |item| items << item }

    items.select(&.kind.text?).map(&.text.not_nil!.text).should eq(["hello ", "world"])
    response.stream_final.try(&.response_id).should eq("dw-stream")

    final = response.stream_final.not_nil!
    # The stream's `raw` is the `chat.completion` body a unary reply is.
    final.raw["object"].as_s.should eq("chat.completion")
    final.raw["choices"][0]["finish_reason"].as_s.should eq("stop")
    final.usage.input_tokens.should eq(2)
    final.usage.reasoning_tokens.should be_nil
    final.response_id.should eq("dw-stream")
    server.requests.first["stream"].as_bool.should be_true
    http.close
  end
end
