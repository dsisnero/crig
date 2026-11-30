require "../../spec_helper"

# MiniMax on the v0.43 wire (upstream #2538): both modes drive `ChatWire` with
# MiniMax's dialect quirks. Upstream spells the provider as
# `openai_vendor!(openai::wire::MINIMAX, …)`, and
# `Dialect::gateway("minimax", "https://api.minimax.io/v1", …)` adds no quirk
# beyond the baseline, so `Quirks.compatible` is the whole configuration: a
# specific tool choice reaches the endpoint the way the shared wire spells it
# instead of being refused locally, a tool call whose `arguments` arrive as a
# JSON object decodes, and a stream ends with the folded terminal record and
# the chunk id.
private def minimax_wire_chat(&handler : JSON::Any -> NamedTuple(content_type: String, body: String))
  server = FakeOpenAIChatServer.new(&handler)
  http_server = server.http_server
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }

  client = Crig::Providers::MiniMax::Client.new(
    "test-key",
    "http://127.0.0.1:#{address.port}/v1",
  )
  {server, http_server, client}
end

private def minimax_wire_unary_body : String
  %({
    "id":"chatcmpl-minimax","object":"chat.completion","created":1,"model":"MiniMax-M2.7",
    "choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":"minimax answer"}}],
    "usage":{"prompt_tokens":2,"completion_tokens":1,"total_tokens":3}
  })
end

# An assistant turn as the decoder states it: a reasoning block carrying the
# provider item it arrived in, under the requested route and model. A turn
# another model produced replays its canonical text instead.
private def minimax_wire_reasoning_message(text : String, provider : String, content : String) : Crig::Completion::Message
  Crig::Completion::Message.assistant(
    Crig::Completion::AssistantMessage.new(
      [
        Crig::Completion::AssistantContent.reasoning(text).with_native(JSON.parse(%({"reasoning_content":#{text.to_json}}))),
        Crig::Completion::AssistantContent.text(content),
      ],
      Crig::Completion::Origin.new("openai.chat", provider, Crig::Providers::MiniMax::MINIMAX_M2_7),
    )
  )
end

describe Crig::Providers::MiniMax::CompletionModel do
  it "posts the shared body and forces one specific tool" do
    server, http, client = minimax_wire_chat do |_request|
      {content_type: "application/json", body: minimax_wire_unary_body}
    end

    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("use a tool")],
      preamble: "Be concise",
      tools: [
        Crig::Completion::ToolDefinition.new(
          "alpha",
          "Alpha tool",
          JSON.parse(%({"type":"object","properties":{},"required":[]})),
        ),
      ],
      tool_choice: Crig::Completion::ToolChoice.specific(["alpha"]),
      max_tokens: 64_i64,
    )

    response = client.completion_model(Crig::Providers::MiniMax::MINIMAX_M2_7).completion(request)

    posted = server.requests.first
    posted["model"].as_s.should eq(Crig::Providers::MiniMax::MINIMAX_M2_7)
    posted["messages"][0]["role"].as_s.should eq("system")
    posted["messages"][0]["content"].to_json.should contain("Be concise")
    posted["tools"][0]["type"].as_s.should eq("function")
    posted["tools"][0]["function"]["name"].as_s.should eq("alpha")
    posted["tool_choice"]["type"].as_s.should eq("function")
    posted["tool_choice"]["function"]["name"].as_s.should eq("alpha")
    # MiniMax keeps the legacy output cap upstream's dialect names.
    posted["max_tokens"].as_i64.should eq(64_i64)
    posted.as_h.has_key?("max_completion_tokens").should be_false
    # A unary body carries no `stream` key, as the wire sends it.
    posted.as_h.has_key?("stream").should be_false

    response.choice.first.text.not_nil!.text.should eq("minimax answer")
    response.provider.should eq("minimax")
    response.raw_response["choices"].as_a.first["finish_reason"].as_s.should eq("stop")
    http.close
  end

  it "decodes a tool call whose arguments arrive as an object" do
    _server, http, client = minimax_wire_chat do |_request|
      {
        content_type: "application/json",
        body:         %({
          "id":"chatcmpl-minimax-call","object":"chat.completion","created":1,"model":"MiniMax-M2.7",
          "choices":[{"index":0,"finish_reason":"tool_calls","message":{
            "role":"assistant","tool_calls":[{"id":"call_1","type":"function",
              "function":{"name":"weather","arguments":{"city":"Paris"}}}]
          }}],
          "usage":{"prompt_tokens":3,"completion_tokens":2,"total_tokens":5}
        }),
      }
    end

    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("weather?")],
      tools: [
        Crig::Completion::ToolDefinition.new(
          "weather",
          "Weather tool",
          JSON.parse(%({"type":"object","properties":{}})),
        ),
      ],
    )

    response = client.completion_model(Crig::Providers::MiniMax::MINIMAX_M2_7).completion(request)

    call = response.choice.to_a.find(&.kind.tool_call?).not_nil!.tool_call.not_nil!
    call.function.name.should eq("weather")
    # MiniMax sends arguments as a JSON object; the shared decoder keeps it
    # instead of failing on a non-string payload.
    call.function.arguments.should eq(JSON.parse(%({"city":"Paris"})))
    http.close
  end

  it "replays the reasoning this wire issued and rebuilds a foreign turn canonically" do
    server, http, client = minimax_wire_chat do |_request|
      {content_type: "application/json", body: minimax_wire_unary_body}
    end

    own = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.user("plan"),
        minimax_wire_reasoning_message("tool planning", "minimax", "done"),
        Crig::Completion::Message.user("continue"),
      ],
    )
    client.completion_model(Crig::Providers::MiniMax::MINIMAX_M2_7).completion(own)
    server.requests.last["messages"].as_a[1]["reasoning_content"].as_s.should eq("tool planning")

    foreign = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.user("plan"),
        minimax_wire_reasoning_message("openai thought", "openai", "done"),
        Crig::Completion::Message.user("continue"),
      ],
    )
    client.completion_model(Crig::Providers::MiniMax::MINIMAX_M2_7).completion(foreign)
    # A foreign turn replays its canonical text, and this dialect quotes no
    # reasoning field.
    foreign_message = server.requests.last["messages"].as_a[1]
    foreign_message["content"].should eq(JSON::Any.new("openai thoughtdone"))
    foreign_message.as_h.has_key?("reasoning_content").should be_false
    http.close
  end

  it "streams text with the terminal record the reply built" do
    server, http, client = minimax_wire_chat do |_request|
      {
        content_type: "text/event-stream",
        body:         <<-SSE,
data: {"id":"chatcmpl-minimax-stream","model":"MiniMax-M2.7","object":"chat.completion.chunk","choices":[{"index":0,"delta":{"content":"hello "}}]}

data: {"id":"chatcmpl-minimax-stream","model":"MiniMax-M2.7","object":"chat.completion.chunk","choices":[{"index":0,"delta":{"content":"world"},"finish_reason":"stop"}],"usage":{"prompt_tokens":2,"completion_tokens":2,"total_tokens":4}}

data: [DONE]


SSE
      }
    end

    response = client.completion_model(Crig::Providers::MiniMax::MINIMAX_M2_7)
      .stream(Crig::Completion::Request::CompletionRequest.new(
        chat_history: [Crig::Completion::Message.user("hi")],
      ))
    items = [] of Crig::StreamedAssistantContent(Crig::Client::FinalCompletionResponse)
    response.each_item { |item| items << item }

    items.select(&.kind.text?).map(&.text.not_nil!.text).should eq(["hello ", "world"])
    response.stream_final.try(&.response_id).should eq("chatcmpl-minimax-stream")

    final = response.stream_final.not_nil!
    # The stream's `raw` is the `chat.completion` body a unary reply is.
    final.raw["object"].as_s.should eq("chat.completion")
    final.raw["choices"][0]["finish_reason"].as_s.should eq("stop")
    final.usage.input_tokens.should eq(2)
    final.response_id.should eq("chatcmpl-minimax-stream")

    posted = server.requests.first
    posted["stream"].as_bool.should be_true
    posted["stream_options"]["include_usage"].as_bool.should be_true
    http.close
  end
end
