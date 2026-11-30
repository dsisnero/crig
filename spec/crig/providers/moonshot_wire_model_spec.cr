require "../../spec_helper"

# Moonshot through the configured v0.44 shared client: native history,
# post-merge tool choice steering and one decoder for both reply shapes.
private def moonshot_wire_chat(&handler : JSON::Any -> NamedTuple(content_type: String, body: String))
  server = FakeOpenAIChatServer.new(&handler)
  http_server = server.http_server
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }

  client = Crig::Providers::Moonshot.new("test-key").config.with_base_url("http://127.0.0.1:#{address.port}/v1").client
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
  content_parts = [
    Crig::Completion::AssistantContent.reasoning(text).with_native(JSON.parse(%({"reasoning_content":#{text.to_json}}))),
    Crig::Completion::AssistantContent.text(content),
  ]
  Crig::Completion::Message.assistant(Crig::Completion::AssistantMessage.new(content_parts, Crig::Completion::Origin.new("openai.chat", issuer, Crig::Providers::Moonshot::KIMI_K3), Crig::Completion::StopReason.stop))
end

describe "Moonshot native public completion model" do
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

    response = client.completion(Crig::Providers::Moonshot::KIMI_K3).call(request)

    posted = server.requests.first
    posted["model"].as_s.should eq(Crig::Providers::Moonshot::KIMI_K3)
    posted["messages"][0]["role"].as_s.should eq("system")
    posted["messages"][0]["content"].should eq(JSON.parse(%([{"type":"text","text":"Be concise"}])))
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
    client = Crig::Providers::Moonshot.new("test-key").config.with_base_url("http://127.0.0.1:1/v1").client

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
      client.completion(Crig::Providers::Moonshot::KIMI_K3).call(request)
    end
  end

  it "replays own native reasoning and rebuilds foreign turns canonically" do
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
    client.completion(Crig::Providers::Moonshot::KIMI_K3).call(own)
    server.requests.last["messages"].as_a[1]["reasoning_content"].as_s.should eq("tool planning")

    foreign = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.user("plan"),
        moonshot_wire_reasoning_message("openai thought", "openai", "done"),
        Crig::Completion::Message.user("continue"),
      ],
    )
    client.completion(Crig::Providers::Moonshot::KIMI_K3).call(foreign)
    server.requests.last["messages"].as_a[1].should eq(JSON.parse(%({"role":"assistant","content":"openai thoughtdone","reasoning_content":""})))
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

    response = client.completion(Crig::Providers::Moonshot::KIMI_K3)
      .stream(Crig::Completion::Request::CompletionRequest.new(
        chat_history: [Crig::Completion::Message.user("hi")],
      ))
    chunks = [] of String
    while item = response.next_item
      if item.kind.event? && (event = item.event) && event.event.text?
        chunks << (event.text || "")
      end
    end
    chunks.should eq(["hello ", "world"])
    final = response.finish
    final.message_id.should eq("chatcmpl-moonshot-stream")
    final.raw_response["object"].as_s.should eq("chat.completion")
    final.raw_response["choices"][0]["finish_reason"].as_s.should eq("stop")
    final.usage.input_tokens.should eq(2)
    final.response_id.should eq("chatcmpl-moonshot-stream")

    posted = server.requests.first
    posted["stream"].as_bool.should be_true
    posted["stream_options"]["include_usage"].as_bool.should be_true
    http.close
  end
end
