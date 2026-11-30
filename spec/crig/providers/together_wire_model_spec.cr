require "../../spec_helper"

# Together AI on the v0.43 wire (upstream #2538): both modes drive `ChatWire`
# with Together's dialect quirks. Upstream spells the provider as
# `openai_vendor!(openai::wire::TOGETHER, …)`, whose `Dialect::gateway` differs
# from the baseline in three ways that matter here: structured output is per
# model, so an `output_schema` is never sent as `response_format`; the chat path
# carries its own `/v1` (the API base URL is the bare host
# `https://api.together.xyz`); and only one specific tool can be forced — a
# multi-name choice raises the shared conversion's error. The mixed
# `additional_params.tools` split (function entries join the typed tools, native
# entries stay behind) and the legacy `max_tokens` cap are the shared rules.
private def together_wire_chat(&handler : JSON::Any -> NamedTuple(content_type: String, body: String))
  server = FakeOpenAIChatServer.new(&handler)
  http_server = server.http_server
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }

  # The dialect's base URL is the bare host: every path carries its own `/v1`.
  client = Crig::Providers::Together::Client.new(
    "test-key",
    "http://127.0.0.1:#{address.port}",
  )
  {server, http_server, client}
end

private def together_wire_unary_body : String
  %({
    "id":"chatcmpl-together","object":"chat.completion","created":1,"model":"meta-llama/Llama-3.3-70B",
    "choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":"together answer"}}],
    "usage":{"prompt_tokens":2,"completion_tokens":1,"total_tokens":3}
  })
end

private def together_wire_tool : Crig::Completion::ToolDefinition
  Crig::Completion::ToolDefinition.new(
    "alpha",
    "Alpha tool",
    JSON.parse(%({"type":"object","properties":{},"required":[]})),
  )
end

# An assistant turn as the decoder states it: a reasoning block carrying the
# provider item it arrived in, under the requested route and model. A turn
# another model produced replays its canonical text instead.
private def together_wire_reasoning_message(text : String, provider : String, content : String) : Crig::Completion::Message
  Crig::Completion::Message.assistant(
    Crig::Completion::AssistantMessage.new(
      [
        Crig::Completion::AssistantContent.reasoning(text).with_native(JSON.parse(%({"reasoning_content":#{text.to_json}}))),
        Crig::Completion::AssistantContent.text(content),
      ],
      Crig::Completion::Origin.new("openai.chat", provider, "meta-llama/Llama-3.3-70B"),
    )
  )
end

describe Crig::Providers::Together::CompletionModel do
  it "posts the shared body to the dialect's /v1 path with the legacy cap" do
    server, http, client = together_wire_chat do |_request|
      {content_type: "application/json", body: together_wire_unary_body}
    end

    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("use a tool")],
      preamble: "Be concise",
      tools: [together_wire_tool],
      tool_choice: Crig::Completion::ToolChoice.specific(["alpha"]),
      max_tokens: 64_i64,
      output_schema: JSON.parse(%({"title":"Answer","type":"object","properties":{}})),
    )

    response = client.completion_model("meta-llama/Llama-3.3-70B").completion(request)

    posted = server.requests.first
    posted["model"].as_s.should eq("meta-llama/Llama-3.3-70B")
    posted["messages"][0]["role"].as_s.should eq("system")
    posted["messages"][0]["content"].to_json.should contain("Be concise")
    posted["tools"][0]["type"].as_s.should eq("function")
    posted["tools"][0]["function"]["name"].as_s.should eq("alpha")
    posted["tool_choice"]["type"].as_s.should eq("function")
    posted["tool_choice"]["function"]["name"].as_s.should eq("alpha")
    # Together keeps the legacy output cap upstream's dialect names.
    posted["max_tokens"].as_i64.should eq(64_i64)
    posted.as_h.has_key?("max_completion_tokens").should be_false
    # Structured output is per model on Together, so no `response_format`.
    posted.as_h.has_key?("response_format").should be_false
    # A unary body carries no `stream` key, as the wire sends it.
    posted.as_h.has_key?("stream").should be_false

    response.choice.first.text.not_nil!.text.should eq("together answer")
    response.provider.should eq("together")
    response.raw_response["choices"].as_a.first["finish_reason"].as_s.should eq("stop")
    http.close
  end

  it "refuses a multi-name specific choice with the shared exactly-one error" do
    # Nothing needs to be listening: the conversion refuses before encoding.
    client = Crig::Providers::Together::Client.new("test-key", "http://127.0.0.1:1")

    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("use a tool")],
      tools: [together_wire_tool],
      tool_choice: Crig::Completion::ToolChoice.specific(["alpha", "beta"]),
    )

    expect_raises(Crig::ProviderError, /Provider only supports forcing exactly one specific tool/) do
      client.completion_model("meta-llama/Llama-3.3-70B").completion(request)
    end
  end

  it "splits additional_params.tools by shape" do
    server, http, client = together_wire_chat do |_request|
      {content_type: "application/json", body: together_wire_unary_body}
    end

    # A function entry joins the typed tools, so it travels as a typed
    # definition rather than as a raw pass-through entry.
    function_only = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("look up")],
      additional_params: JSON.parse(%({
        "tools":[
          {"type":"function","function":{"name":"lookup","description":"Look up","parameters":{"type":"object","properties":{}}}}
        ]
      })),
    )
    client.completion_model("meta-llama/Llama-3.3-70B").completion(function_only)
    function_tools = server.requests.last["tools"].as_a
    function_tools.size.should eq(1)
    function_tools[0]["type"].as_s.should eq("function")
    function_tools[0]["function"]["name"].as_s.should eq("lookup")
    function_tools[0]["function"]["description"].as_s.should eq("Look up")

    # A native entry is not a function tool: it stays a pass-through parameter
    # for the dialect, exactly as upstream's flattening leaves it.
    native_only = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("search")],
      additional_params: JSON.parse(%({
        "tools":[{"type":"builtin_function","function":{"name":"web_search"}}]
      })),
    )
    client.completion_model("meta-llama/Llama-3.3-70B").completion(native_only)
    native_tools = server.requests.last["tools"].as_a
    native_tools.size.should eq(1)
    native_tools[0]["type"].as_s.should eq("builtin_function")
    native_tools[0]["function"]["name"].as_s.should eq("web_search")
    http.close
  end

  it "replays the reasoning this wire issued and rebuilds a foreign turn canonically" do
    server, http, client = together_wire_chat do |_request|
      {content_type: "application/json", body: together_wire_unary_body}
    end

    own = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.user("plan"),
        together_wire_reasoning_message("tool planning", "together", "done"),
        Crig::Completion::Message.user("continue"),
      ],
    )
    client.completion_model("meta-llama/Llama-3.3-70B").completion(own)
    server.requests.last["messages"].as_a[1]["reasoning_content"].as_s.should eq("tool planning")

    foreign = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.user("plan"),
        together_wire_reasoning_message("openai thought", "openai", "done"),
        Crig::Completion::Message.user("continue"),
      ],
    )
    client.completion_model("meta-llama/Llama-3.3-70B").completion(foreign)
    # A foreign turn replays its canonical text, and this dialect quotes no
    # reasoning field.
    foreign_message = server.requests.last["messages"].as_a[1]
    foreign_message["content"].should eq(JSON::Any.new("openai thoughtdone"))
    foreign_message.as_h.has_key?("reasoning_content").should be_false
    http.close
  end

  it "streams text with the terminal record the reply built" do
    server, http, client = together_wire_chat do |_request|
      {
        content_type: "text/event-stream",
        body:         <<-SSE,
data: {"id":"chatcmpl-together-stream","model":"meta-llama/Llama-3.3-70B","object":"chat.completion.chunk","choices":[{"index":0,"delta":{"content":"hello "}}]}

data: {"id":"chatcmpl-together-stream","model":"meta-llama/Llama-3.3-70B","object":"chat.completion.chunk","choices":[{"index":0,"delta":{"content":"world"},"finish_reason":"stop"}],"usage":{"prompt_tokens":2,"completion_tokens":2,"total_tokens":4}}

data: [DONE]


SSE
      }
    end

    response = client.completion_model("meta-llama/Llama-3.3-70B")
      .stream(Crig::Completion::Request::CompletionRequest.new(
        chat_history: [Crig::Completion::Message.user("hi")],
      ))
    items = [] of Crig::StreamedAssistantContent(Crig::Client::FinalCompletionResponse)
    response.each_item { |item| items << item }

    items.select(&.kind.text?).map(&.text.not_nil!.text).should eq(["hello ", "world"])
    response.stream_final.try(&.response_id).should eq("chatcmpl-together-stream")

    final = response.stream_final.not_nil!
    # The stream's `raw` is the `chat.completion` body a unary reply is.
    final.raw["object"].as_s.should eq("chat.completion")
    final.raw["choices"][0]["finish_reason"].as_s.should eq("stop")
    final.usage.input_tokens.should eq(2)
    final.response_id.should eq("chatcmpl-together-stream")

    posted = server.requests.first
    posted["stream"].as_bool.should be_true
    posted["stream_options"]["include_usage"].as_bool.should be_true
    http.close
  end
end
