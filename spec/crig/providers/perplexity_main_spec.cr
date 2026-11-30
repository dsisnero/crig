require "../../spec_helper"

describe "Perplexity's model identifiers" do
  it "names the sonar models" do
    Crig::Providers::Perplexity::SONAR.should eq("sonar")
    Crig::Providers::Perplexity::SONAR_PRO.should eq("sonar_pro")
  end
end

describe Crig::Providers::Perplexity::Message do
  it "deserializes and serializes typed perplexity messages" do
    message = Crig::Providers::Perplexity::Message.from_json_value(JSON.parse(%({
      "role":"user",
      "content":"Hello, how can I help you?"
    })))

    message.role.should eq(Crig::Providers::Perplexity::Role::User)
    message.content.should eq("Hello, how can I help you?")

    serialized = Crig::Providers::Perplexity::Message.new(
      Crig::Providers::Perplexity::Role::Assistant,
      "I am here to assist you."
    ).to_json_value
    serialized["role"].as_s.should eq("assistant")
    serialized["content"].as_s.should eq("I am here to assist you.")
  end

  it "round-trips between core text-only messages and perplexity messages" do
    user_message = Crig::Completion::Message.user("User message")
    assistant_message = Crig::Completion::Message.assistant("Assistant message")

    converted_user_message = Crig::Providers::Perplexity::Message.from_core_message(user_message)
    converted_assistant_message = Crig::Providers::Perplexity::Message.from_core_message(assistant_message)

    converted_user_message.role.should eq(Crig::Providers::Perplexity::Role::User)
    converted_user_message.content.should eq("User message")
    converted_assistant_message.role.should eq(Crig::Providers::Perplexity::Role::Assistant)
    converted_assistant_message.content.should eq("Assistant message")

    converted_user_message.to_core_message.should eq(user_message)
    converted_assistant_message.to_core_message.should eq(assistant_message)
  end

  it "strips tool-exchange history while retaining user and assistant turns" do
    tool_call = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.tool_call("call_1", "lookup", JSON.parse(%({}))).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
      )
    )
    tool_result = Crig::Completion::Message.tool_result_with_call_id("lookup", "call_1", "result")
    request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).many([
        Crig::Completion::Message.user("Look it up."),
        tool_call,
        tool_result,
        Crig::Completion::Message.assistant("It is crimson."),
        Crig::Completion::Message.user("Thanks!"),
      ])
    )

    payload = Crig::Providers::Perplexity::PerplexityCompletionRequest.from_request(Crig::Providers::Perplexity::SONAR, request).to_json_value
    payload["messages"].as_a.map { |item| item["role"].as_s }.should eq(["user", "assistant", "user"])
  end

  it "retains user text co-located with a tool result while dropping the tool exchange" do
    text = Crig::Completion::UserContent.text("Use the cached answer.")
    tool_result = Crig::Completion::UserContent.tool_result("lookup", "crimson")
    mixed_user_turn = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
        text.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        tool_result.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
      ]),
    )
    request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(mixed_user_turn),
    )

    payload = Crig::Providers::Perplexity::PerplexityCompletionRequest
      .from_request(Crig::Providers::Perplexity::SONAR, request)
      .to_json_value

    payload["messages"].as_a.should eq(JSON.parse(%([
      {"role":"user","content":"Use the cached answer."}
    ])).as_a)
  end

  it "flattens text-only user content into Perplexity's plain message body" do
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
        Crig::Completion::UserContent.text("First.").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        Crig::Completion::UserContent.text("Second.").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
      ])
    )

    Crig::Providers::Perplexity::Message.from_core_message(message).content.should eq("First.\nSecond.")
  end

  it "preserves mixed text and image user content as an array" do
    image = Crig::Completion::UserContent.image_url("https://example.com/image.png")
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
        Crig::Completion::UserContent.text("Look:").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        image.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
      ]),
    )
    request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(message),
    )

    payload = Crig::Providers::Perplexity::PerplexityCompletionRequest
      .from_request(Crig::Providers::Perplexity::SONAR, request)
      .to_json_value

    payload["messages"][0]["content"].as_a.should eq(JSON.parse(%([
      {"type":"text","text":"Look:"},
      {"type":"image_url","image_url":{"url":"https://example.com/image.png","detail":"auto"}}
    ])).as_a)
  end

  it "retains assistant text while stripping a co-located tool call" do
    assistant = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
        Crig::Completion::AssistantContent.text("The answer is crimson.").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        Crig::Completion::AssistantContent.tool_call("call_1", "lookup", JSON.parse(%({}))).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
      ]),
    )
    request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(assistant),
    )

    payload = Crig::Providers::Perplexity::PerplexityCompletionRequest
      .from_request(Crig::Providers::Perplexity::SONAR, request)
      .to_json_value

    payload["messages"].as_a.should eq(JSON.parse(%([
      {"role":"assistant","content":"The answer is crimson."}
    ])).as_a)
  end

  it "drops an assistant turn that contains only reasoning" do
    reasoning = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.reasoning("hidden").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
      ),
    )
    request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).many([
        Crig::Completion::Message.user("hello"),
        reasoning,
      ]),
    )

    payload = Crig::Providers::Perplexity::PerplexityCompletionRequest
      .from_request(Crig::Providers::Perplexity::SONAR, request)
      .to_json_value

    payload["messages"].as_a.should eq(JSON.parse(%([
      {"role":"user","content":"hello"}
    ])).as_a)
  end

  it "drops unsupported tools and tool choice from the request payload" do
    tool = Crig::Completion::ToolDefinition.new("lookup", "Lookup", JSON.parse(%({"type":"object"})))
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
      .tool(tool)
      .tool_choice(Crig::Completion::ToolChoice.required)
      .build

    payload = Crig::Providers::Perplexity::PerplexityCompletionRequest
      .from_request(Crig::Providers::Perplexity::SONAR, request)
      .to_json_value

    payload.as_h.has_key?("tools").should be_false
    payload.as_h.has_key?("tool_choice").should be_false
  end

  it "merges consecutive same-role turns after sanitizing history" do
    request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).many([
        Crig::Completion::Message.user("First."),
        Crig::Completion::Message.user("Second."),
        Crig::Completion::Message.assistant("Acknowledged."),
      ])
    )

    payload = Crig::Providers::Perplexity::PerplexityCompletionRequest
      .from_request(Crig::Providers::Perplexity::SONAR, request)
      .to_json_value

    messages = payload["messages"].as_a
    messages.map { |item| item["role"].as_s }.should eq(["user", "assistant"])
    messages.first["content"].as_s.should eq("First.\nSecond.")
  end
end

describe Crig::Providers::Perplexity::Client do
  it "supports rust-shaped client initialization" do
    client = Crig::Providers::Perplexity::Client.new("dummy-key")
    builder_client = Crig::Providers::Perplexity::Client.builder
      .api_key("dummy-key")
      .build

    client.api_key.token.should eq("dummy-key")
    builder_client.api_key.token.should eq("dummy-key")
  end

  it "posts perplexity chat completions requests and parses the returned response" do
    server = FakeOpenAIChatServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({
          "id":"pplx_1",
          "model":"sonar",
          "object":"chat.completion",
          "created":1,
          "choices":[{
            "index":0,
            "finish_reason":"stop",
            "message":{"role":"assistant","content":"perplexity answer"},
            "delta":{"role":"assistant","content":"perplexity answer"}
          }],
          "usage":{"prompt_tokens":2,"completion_tokens":1,"total_tokens":3}
        }),
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Perplexity::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    response = client.completion_model(Crig::Providers::Perplexity::SONAR)
      .completion(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build)

    response.choice.first.text.not_nil!.text.should eq("perplexity answer")
    response.usage.total_tokens.should eq(3)
    posted = server.requests.first
    posted["model"].as_s.should eq(Crig::Providers::Perplexity::SONAR)
    posted["messages"].as_a.first["role"].as_s.should eq("user")
    # The wire omits the mode on a unary body; only a stream asks for one.
    posted.as_h.has_key?("stream").should be_false

    http_server.close
  end

  it "parses perplexity streaming text deltas" do
    server = FakeOpenAIChatServer.new do |_request|
      {
        content_type: "text/event-stream",
        body:         <<-SSE,
data: {"id":"pplx-stream","model":"sonar","choices":[{"index":0,"delta":{"role":"assistant","content":"hello "}}]}

data: {"id":"pplx-stream","model":"sonar","choices":[{"index":0,"delta":{"role":"assistant","content":"world"},"finish_reason":"stop"}],"usage":{"prompt_tokens":2,"completion_tokens":2,"total_tokens":4}}

data: [DONE]


SSE
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Perplexity::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    response = client.completion_model(Crig::Providers::Perplexity::SONAR_PRO)
      .stream(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build)

    items = [] of Crig::StreamedAssistantContent(Crig::Client::FinalCompletionResponse)
    response.each_item { |item| items << item }

    items.select(&.kind.text?).map { |item| item.text.not_nil!.text }.should eq(["hello ", "world"])
    items.last.kind.final?.should be_true
    response.stream_final.try(&.response_id).should eq("pplx-stream")

    http_server.close
  end
end
