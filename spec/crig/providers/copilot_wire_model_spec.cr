require "../../spec_helper"

# Copilot's Chat half on the v0.43 wire (upstream #2538). Upstream spells the
# provider with `providers::copilot::wire::DIALECT`, a `Dialect::gateway` whose
# chat quirks are the baseline `Quirks::openai()`: the differences it declares
# (`hooks`, `verify_path: ""`, the embedding quirks and the Responses quirks)
# are not chat rules. So the wire uses `Quirks.compatible` — structured output
# travels as `response_format`, the legacy `max_tokens` cap is kept, and the one
# Copilot-specific rule is the editor-identity envelope, which the client builds
# per request (including a fresh `x-request-id`). The base URL is the bare host,
# so chat lives at `/chat/completions`, and the reply header `x-request-id`
# carries the transport request id.
private def copilot_wire_client(base_url : String) : Crig::Providers::Copilot::Client
  Crig::Providers::Copilot::Client.new("test-token", base_url)
end

private def copilot_wire_unary_body : String
  %({
    "id":"chatcmpl-copilot","object":"chat.completion","created":1,"model":"gpt-4o",
    "choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":"copilot answer"}}],
    "usage":{"prompt_tokens":2,"completion_tokens":1,"total_tokens":3}
  })
end

private def copilot_wire_tool : Crig::Completion::ToolDefinition
  Crig::Completion::ToolDefinition.new(
    "alpha",
    "Alpha tool",
    JSON.parse(%({"type":"object","properties":{},"required":[]})),
  )
end

private def copilot_wire_prompt(text : String = "hello") : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user(text)],
  )
end

describe Crig::Providers::Copilot::CompletionModel do
  it "posts the shared body to the bare-host /chat/completions with the legacy cap" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.headers["x-request-id"] = "req_copilot_unary"
      context.response.print(copilot_wire_unary_body)
    end
    next unless server

    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("use a tool")],
      preamble: "Be concise",
      tools: [copilot_wire_tool],
      tool_choice: Crig::Completion::ToolChoice.specific(["alpha"]),
      max_tokens: 64_i64,
    )

    response = copilot_wire_client(server.base_url).completion_model("gpt-4o").completion(request)

    sent = server.requests.first
    sent.method.should eq("POST")
    # The dialect's base URL is the bare host, so the chat path carries no `/v1`.
    sent.path.should eq("/chat/completions")

    posted = JSON.parse(sent.body)
    posted["model"].as_s.should eq("gpt-4o")
    posted["messages"][0]["role"].as_s.should eq("system")
    posted["messages"][0]["content"].to_json.should contain("Be concise")
    posted["tools"][0]["type"].as_s.should eq("function")
    posted["tools"][0]["function"]["name"].as_s.should eq("alpha")
    # A specific choice reaches the endpoint as the wire spells it.
    posted["tool_choice"]["type"].as_s.should eq("function")
    posted["tool_choice"]["function"]["name"].as_s.should eq("alpha")
    # Copilot's chat quirks are the baseline, so the cap stays `max_tokens`.
    posted["max_tokens"].as_i64.should eq(64_i64)
    posted.as_h.has_key?("max_completion_tokens").should be_false
    # A unary body carries no `stream` key.
    posted.as_h.has_key?("stream").should be_false

    response.choice.first.text.not_nil!.text.should eq("copilot answer")
    response.provider.should eq("copilot")
    response.raw_response["choices"].as_a.first["finish_reason"].as_s.should eq("stop")
    response.provider_request_id.should eq("req_copilot_unary")
    server.close
  end

  it "sends an output schema as response_format, as the baseline dialect does" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(copilot_wire_unary_body)
    end
    next unless server

    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("answer")],
      output_schema: JSON.parse(%({"title":"Answer","type":"object","properties":{}})),
    )
    copilot_wire_client(server.base_url).completion_model("gpt-4o").completion(request)

    posted = JSON.parse(server.requests.first.body)
    posted["response_format"]["type"].as_s.should eq("json_schema")
    posted["response_format"]["json_schema"]["name"].as_s.should eq("Answer")
    server.close
  end

  it "carries the editor-identity envelope with a fresh request id per call" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(copilot_wire_unary_body)
    end
    next unless server

    model = copilot_wire_client(server.base_url).completion_model("gpt-4o")
    model.completion(copilot_wire_prompt)
    model.completion(copilot_wire_prompt)

    first, second = server.requests
    first.headers["Authorization"].should eq("Bearer test-token")
    first.headers["editor-version"].should eq(Crig::Providers::Copilot::EDITOR_VERSION)
    first.headers["editor-plugin-version"].should eq(Crig::Providers::Copilot::EDITOR_PLUGIN_VERSION)
    first.headers["copilot-integration-id"].should eq("vscode-chat")
    first.headers["openai-intent"].should eq("conversation-panel")
    first.headers["x-github-api-version"].should eq(Crig::Providers::Copilot::API_VERSION)
    first.headers["X-Initiator"].should eq("user")
    first.headers["copilot-vision-request"]?.should be_nil

    # The identity header is minted per request, not once per client.
    first.headers["x-request-id"].should_not be_empty
    first.headers["x-request-id"].should_not eq(second.headers["x-request-id"])
    server.close
  end

  it "declares the agent initiator once the history holds an assistant turn" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(copilot_wire_unary_body)
    end
    next unless server

    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.user("hi"),
        Crig::Completion::Message.assistant("hello"),
        Crig::Completion::Message.user("again"),
      ],
    )
    copilot_wire_client(server.base_url).completion_model("gpt-4o").completion(request)

    server.requests.first.headers["X-Initiator"].should eq("agent")
    server.close
  end

  it "keeps the transport's status, headers and the reply's request id on a refusal" do
    server = LocalSpecServer.start do |context|
      context.response.status_code = 429
      context.response.content_type = "application/json"
      context.response.headers["x-request-id"] = "req_copilot_refused"
      context.response.headers["Retry-After"] = "11"
      context.response.print(%({"message":"rate limit exceeded"}))
    end
    next unless server

    error = expect_raises(Crig::ProviderError) do
      copilot_wire_client(server.base_url).completion_model("gpt-4o").completion(copilot_wire_prompt)
    end

    error.kind.provider_response?.should be_true
    error.provider_response_status.should eq(429)
    error.provider_response_body.should eq(%({"message":"rate limit exceeded"}))
    error.provider_response_headers.not_nil!["Retry-After"].should eq("11")
    # The reply's `x-request-id`, which is what `request_id_header:` reads.
    error.provider_request_id.should eq("req_copilot_refused")
    server.close
  end

  it "streams text with the terminal record the reply built" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "text/event-stream"
      context.response.headers["x-request-id"] = "req_copilot_stream"
      context.response.print(
        %(data: {"id":"chatcmpl-copilot-stream","model":"gpt-4o","object":"chat.completion.chunk",) +
        %("choices":[{"index":0,"delta":{"content":"hello "}}]}\n\n)
      )
      context.response.flush
      context.response.print(
        %(data: {"id":"chatcmpl-copilot-stream","model":"gpt-4o","object":"chat.completion.chunk",) +
        %("choices":[{"index":0,"delta":{"content":"world"},"finish_reason":"stop"}],) +
        %("usage":{"prompt_tokens":2,"completion_tokens":2,"total_tokens":4}}\n\n)
      )
      context.response.print("data: [DONE]\n\n")
    end
    next unless server

    response = copilot_wire_client(server.base_url).completion_model("gpt-4o").stream(copilot_wire_prompt)
    items = [] of Crig::StreamedAssistantContent(Crig::Client::FinalCompletionResponse)
    response.each_item { |item| items << item }

    items.select(&.kind.text?).map(&.text.not_nil!.text).should eq(["hello ", "world"])
    # The wire records the chunk id as the message id.
    response.stream_final.try(&.response_id).should eq("chatcmpl-copilot-stream")

    final = response.stream_final.not_nil!
    # The stream's `raw` is the `chat.completion` body a unary reply is.
    final.raw["object"].as_s.should eq("chat.completion")
    final.raw["choices"][0]["finish_reason"].as_s.should eq("stop")
    final.usage.input_tokens.should eq(2)
    final.response_id.should eq("chatcmpl-copilot-stream")
    final.provider_request_id.should eq("req_copilot_stream")

    posted = JSON.parse(server.requests.first.body)
    posted["stream"].as_bool.should be_true
    posted["stream_options"]["include_usage"].as_bool.should be_true
    server.close
  end

  it "still routes a codex model to /responses" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(%({
        "id":"resp_1","object":"response","created_at":1,"status":"completed","model":"gpt-5.3-codex",
        "usage":{"input_tokens":2,"input_tokens_details":{"cached_tokens":0},
                 "output_tokens":1,"output_tokens_details":{"reasoning_tokens":0},"total_tokens":3},
        "output":[{"type":"message","id":"msg_1","role":"assistant","status":"completed",
                   "content":[{"type":"output_text","text":"codex answer"}]}],
        "tools":[]
      }))
    end
    next unless server

    response = copilot_wire_client(server.base_url)
      .completion_model(Crig::Providers::Copilot::GPT_5_3_CODEX)
      .completion(copilot_wire_prompt)

    # The provider decides the route before a wire is built, so the codex half
    # stays on the Responses path.
    server.requests.first.path.should eq("/responses")
    response.choice.first.text.not_nil!.text.should eq("codex answer")
    server.close
  end

  it "routes any codex-named model to /responses, not only the listed ones" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(%({
        "id":"resp_1","object":"response","created_at":1,"status":"completed","model":"gpt-6-codex",
        "usage":{"input_tokens":2,"input_tokens_details":{"cached_tokens":0},
                 "output_tokens":1,"output_tokens_details":{"reasoning_tokens":0},"total_tokens":3},
        "output":[{"type":"message","id":"msg_1","role":"assistant","status":"completed",
                   "content":[{"type":"output_text","text":"codex answer"}]}],
        "tools":[]
      }))
    end
    next unless server

    response = copilot_wire_client(server.base_url)
      .completion_model("gpt-6-codex")
      .completion(copilot_wire_prompt)

    # Upstream's `routes_through_responses` asks whether the model's name
    # contains `codex`, so a model this build has never listed still takes the
    # Responses route.
    server.requests.first.path.should eq("/responses")
    response.choice.first.text.not_nil!.text.should eq("codex answer")
    server.close
  end

  it "carries the chat route's strict-tools and array-content opt-ins" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(copilot_wire_unary_body)
    end
    next unless server

    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.user("look it up"),
        Crig::Completion::Message.new(
          Crig::Completion::Message::Role::Assistant,
          Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
            Crig::Completion::AssistantContent.tool_call("call_1", "alpha", JSON.parse("{}")),
          ),
        ),
        Crig::Completion::Message.new(
          Crig::Completion::Message::Role::User,
          Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
            Crig::Completion::UserContent.tool_result("call_1", "done"),
          ),
        ),
      ],
      tools: [copilot_wire_tool],
    )

    copilot_wire_client(server.base_url)
      .completion_model(Crig::Providers::Copilot::GPT_4O)
      .with_strict_tools
      .with_tool_result_array_content
      .completion(request)

    posted = JSON.parse(server.requests.first.body)
    # Upstream's `CopilotWire` opts the chat route into both: the tool schema is
    # sanitized for strict mode and the tool result travels as content blocks.
    posted["tools"][0]["function"]["strict"].as_bool.should be_true
    tool_message = posted["messages"].as_a.find { |message| message["role"].as_s == "tool" }
    tool_message.should_not be_nil
    tool_message.not_nil!["content"].as_a.should_not be_empty
    server.close
  end

  it "reads COPILOT_BASE_URL as an alias of GITHUB_COPILOT_API_BASE" do
    previous_primary = ENV["GITHUB_COPILOT_API_BASE"]?
    previous_alias = ENV["COPILOT_BASE_URL"]?
    previous_token = ENV["GITHUB_COPILOT_API_KEY"]?

    ENV["GITHUB_COPILOT_API_KEY"] = "env-token"
    ENV.delete("GITHUB_COPILOT_API_BASE")

    ENV["COPILOT_BASE_URL"] = "http://127.0.0.1:9998"
    Crig::Providers::Copilot::Client.from_env.base_url.should eq("http://127.0.0.1:9998")

    # The primary spelling wins when both are set.
    ENV["GITHUB_COPILOT_API_BASE"] = "http://127.0.0.1:9997"
    Crig::Providers::Copilot::Client.from_env.base_url.should eq("http://127.0.0.1:9997")
  ensure
    if previous_primary
      ENV["GITHUB_COPILOT_API_BASE"] = previous_primary
    else
      ENV.delete("GITHUB_COPILOT_API_BASE")
    end

    if previous_alias
      ENV["COPILOT_BASE_URL"] = previous_alias
    else
      ENV.delete("COPILOT_BASE_URL")
    end

    if previous_token
      ENV["GITHUB_COPILOT_API_KEY"] = previous_token
    else
      ENV.delete("GITHUB_COPILOT_API_KEY")
    end
  end
end
