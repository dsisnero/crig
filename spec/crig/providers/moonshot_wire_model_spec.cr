require "../../spec_helper"

# Moonshot on the v0.43 wire (upstream #2538): both modes drive `ChatWire` with
# Moonshot's dialect quirks. Upstream spells the provider as
# `openai_vendor!(openai::wire::MOONSHOT, …)`, whose deviations from the
# baseline are that it rejects `json_schema` response formats and that it takes
# only `auto`/`none` for a tool choice (`BodyRewrite::Moonshot`), so a
# `required` choice is steered with an extra user turn and a specific one is
# refused before anything is sent. Moonshot keeps the legacy `max_tokens` cap
# and replays only the reasoning it issued.
private def moonshot_wire_chat(&handler : JSON::Any -> NamedTuple(content_type: String, body: String))
  server = FakeOpenAIChatServer.new(&handler)
  http_server = server.http_server
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }

  client = Crig::Providers::Moonshot::Client.new(
    "test-key",
    "http://127.0.0.1:#{address.port}/v1",
  )
  {server, http_server, client}
end

private def moonshot_wire_unary_body : String
  %({
    "id":"chatcmpl-moonshot","object":"chat.completion","created":1,"model":"kimi-k3",
    "choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":"moonshot answer"}}],
    "usage":{"prompt_tokens":2,"completion_tokens":1,"total_tokens":3}
  })
end

private def moonshot_wire_reasoning_message(text : String, issuer : String, content : String) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant,
    Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
      Crig::Completion::AssistantContent.reasoning(text, Crig::Completion::Issuer.new(issuer)).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
      Crig::Completion::AssistantContent.text(content).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
    ])
  )
end

describe Crig::Providers::Moonshot::CompletionModel do
  it "steers a required tool choice with the extra user turn and the legacy cap" do
    server, http, client = moonshot_wire_chat do |_request|
      {content_type: "application/json", body: moonshot_wire_unary_body}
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
      tool_choice: Crig::Completion::ToolChoice.required,
      max_tokens: 64_i64,
    )

    response = client.completion_model(Crig::Providers::Moonshot::KIMI_K3).completion(request)

    posted = server.requests.first
    posted["model"].as_s.should eq(Crig::Providers::Moonshot::KIMI_K3)
    posted["messages"][0]["role"].as_s.should eq("system")
    # One system part serializes as a bare block in Crystal where upstream sends
    # an array of blocks, so match the text through either shape.
    posted["messages"][0]["content"].to_json.should contain("Be concise")
    posted["tools"][0]["type"].as_s.should eq("function")
    posted["tools"][0]["function"]["name"].as_s.should eq("alpha")
    posted["tool_choice"].as_s.should eq("auto")
    posted["messages"].as_a.last["role"].as_s.should eq("user")
    posted["messages"].as_a.last["content"].as_s
      .should eq("Please select a tool to handle the current issue.")
    # Moonshot keeps the legacy output cap upstream's dialect names.
    posted["max_tokens"].as_i64.should eq(64_i64)
    posted.as_h.has_key?("max_completion_tokens").should be_false
    # A unary body carries no `stream` key, as the wire sends it.
    posted.as_h.has_key?("stream").should be_false

    response.choice.first.text.not_nil!.text.should eq("moonshot answer")
    response.provider.should eq("moonshot")
    response.raw_response["choices"].as_a.first["finish_reason"].as_s.should eq("stop")
    http.close
  end

  it "refuses forcing a specific tool before anything is sent" do
    # Nothing needs to be listening: the wire refuses while it encodes, so the
    # transport is never reached.
    client = Crig::Providers::Moonshot::Client.new("test-key", "http://127.0.0.1:1/v1")

    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("use a tool")],
      tools: [
        Crig::Completion::ToolDefinition.new(
          "alpha",
          "Alpha tool",
          JSON.parse(%({"type":"object","properties":{},"required":[]})),
        ),
      ],
      tool_choice: Crig::Completion::ToolChoice.specific(["alpha"]),
    )

    expect_raises(Crig::ProviderError, /Moonshot does not support forcing a specific tool/) do
      client.completion_model(Crig::Providers::Moonshot::KIMI_K3).completion(request)
    end
  end

  it "replays the reasoning Moonshot issued and drops any other issuer's" do
    server, http, client = moonshot_wire_chat do |_request|
      {content_type: "application/json", body: moonshot_wire_unary_body}
    end

    own = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.user("plan"),
        moonshot_wire_reasoning_message("tool planning", "moonshot", "done"),
        Crig::Completion::Message.user("continue"),
      ],
    )
    client.completion_model(Crig::Providers::Moonshot::KIMI_K3).completion(own)
    server.requests.last["messages"].as_a[1]["reasoning_content"].as_s.should eq("tool planning")

    foreign = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.user("plan"),
        moonshot_wire_reasoning_message("openai thought", "openai", "done"),
        Crig::Completion::Message.user("continue"),
      ],
    )
    client.completion_model(Crig::Providers::Moonshot::KIMI_K3).completion(foreign)
    server.requests.last["messages"].as_a[1].as_h.has_key?("reasoning_content").should be_false
    http.close
  end

  it "streams text with the terminal record the reply built" do
    server, http, client = moonshot_wire_chat do |_request|
      {
        content_type: "text/event-stream",
        body:         <<-SSE,
data: {"id":"chatcmpl-moonshot-stream","model":"kimi-k3","object":"chat.completion.chunk","choices":[{"index":0,"delta":{"content":"hello "}}]}

data: {"id":"chatcmpl-moonshot-stream","model":"kimi-k3","object":"chat.completion.chunk","choices":[{"index":0,"delta":{"content":"world"},"finish_reason":"stop"}],"usage":{"prompt_tokens":2,"completion_tokens":2,"total_tokens":4}}

data: [DONE]


SSE
      }
    end

    response = client.completion_model(Crig::Providers::Moonshot::KIMI_K3)
      .stream(Crig::Completion::Request::CompletionRequest.new(
        chat_history: [Crig::Completion::Message.user("hi")],
      ))
    items = [] of Crig::StreamedAssistantContent(Crig::Client::FinalCompletionResponse)
    response.each_item { |item| items << item }

    items.select(&.kind.text?).map(&.text.not_nil!.text).should eq(["hello ", "world"])
    response.message_id.should eq("chatcmpl-moonshot-stream")

    final = response.stream_final.not_nil!
    # The stream's `raw` is the `chat.completion` body a unary reply is.
    final.raw["object"].as_s.should eq("chat.completion")
    final.raw["choices"][0]["finish_reason"].as_s.should eq("stop")
    final.usage.input_tokens.should eq(2)
    final.response_id.should eq("chatcmpl-moonshot-stream")

    posted = server.requests.first
    posted["stream"].as_bool.should be_true
    posted["stream_options"]["include_usage"].as_bool.should be_true
    http.close
  end
end
