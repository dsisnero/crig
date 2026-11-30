require "../../spec_helper"

# Xiaomi MiMo on the v0.43 wire (upstream #2538): both modes drive `ChatWire`
# with Xiaomi MiMo's dialect quirks. Upstream spells the provider as
# `openai_vendor!(openai::wire::XIAOMIMIMO, "Xiaomi MiMo")`, and
# `Dialect::gateway("xiaomimimo", "https://api.xiaomimimo.com/v1",
# "XIAOMI_MIMO_API_KEY")` adds no quirk beyond the baseline, so
# `Quirks.compatible` is the whole configuration. A specific tool choice reaches
# the endpoint the way the shared wire spells it instead of being refused
# locally, the credential travels as the dialect's `Auth::Bearer` (the legacy
# client sent it as `api-key`), and a stream ends with the folded terminal
# record and the chunk id.
private def xiaomimimo_wire_chat(&handler : JSON::Any -> NamedTuple(content_type: String, body: String))
  server = FakeOpenAIChatServer.new(&handler)
  http_server = server.http_server
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }

  client = Crig::Providers::XiaomiMimo::Client.new(
    "test-key",
    "http://127.0.0.1:#{address.port}/v1",
  )
  {server, http_server, client}
end

private def xiaomimimo_wire_unary_body : String
  %({
    "id":"chatcmpl-mimo","object":"chat.completion","created":1,"model":"mimo-v2-pro",
    "choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":"mimo answer"}}],
    "usage":{"prompt_tokens":2,"completion_tokens":1,"total_tokens":3}
  })
end

# An assistant turn as the decoder states it: a reasoning block carrying the
# provider item it arrived in, under the requested route and model. A turn
# another model produced replays its canonical text instead.
private def xiaomimimo_wire_reasoning_message(text : String, provider : String, content : String) : Crig::Completion::Message
  Crig::Completion::Message.assistant(
    Crig::Completion::AssistantMessage.new(
      [
        Crig::Completion::AssistantContent.reasoning(text).with_native(JSON.parse(%({"reasoning_content":#{text.to_json}}))),
        Crig::Completion::AssistantContent.text(content),
      ],
      Crig::Completion::Origin.new("openai.chat", provider, Crig::Providers::XiaomiMimo::MIMO_V2_PRO),
    )
  )
end

describe Crig::Providers::XiaomiMimo::CompletionModel do
  it "posts the shared body with the dialect's credential and forces one specific tool" do
    server, http, client = xiaomimimo_wire_chat do |_request|
      {content_type: "application/json", body: xiaomimimo_wire_unary_body}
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

    response = client.completion_model(Crig::Providers::XiaomiMimo::MIMO_V2_PRO).completion(request)

    posted = server.requests.first
    posted["model"].as_s.should eq(Crig::Providers::XiaomiMimo::MIMO_V2_PRO)
    posted["messages"][0]["role"].as_s.should eq("system")
    posted["messages"][0]["content"].to_json.should contain("Be concise")
    posted["tools"][0]["type"].as_s.should eq("function")
    posted["tools"][0]["function"]["name"].as_s.should eq("alpha")
    posted["tool_choice"]["type"].as_s.should eq("function")
    posted["tool_choice"]["function"]["name"].as_s.should eq("alpha")
    # Xiaomi MiMo keeps the legacy output cap upstream's dialect names.
    posted["max_tokens"].as_i64.should eq(64_i64)
    posted.as_h.has_key?("max_completion_tokens").should be_false
    # A unary body carries no `stream` key, as the wire sends it.
    posted.as_h.has_key?("stream").should be_false
    # Upstream's gateway dialect authenticates with `Auth::Bearer`.
    server.headers.first["Authorization"].should eq("Bearer test-key")

    response.choice.first.text.not_nil!.text.should eq("mimo answer")
    response.provider.should eq("xiaomimimo")
    response.raw_response["choices"].as_a.first["finish_reason"].as_s.should eq("stop")
    http.close
  end

  it "keeps a `required` tool choice when it advertises tools" do
    server, http, client = xiaomimimo_wire_chat do |_request|
      {content_type: "application/json", body: xiaomimimo_wire_unary_body}
    end

    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("use a tool")],
      tools: [
        Crig::Completion::ToolDefinition.new(
          "alpha",
          "Alpha tool",
          JSON.parse(%({"type":"object","properties":{},"required":[]})),
        ),
      ],
      tool_choice: Crig::Completion::ToolChoice.required,
    )
    client.completion_model(Crig::Providers::XiaomiMimo::MIMO_V2_PRO).completion(request)

    server.requests.first["tool_choice"].as_s.should eq("required")
    http.close
  end

  it "replays the reasoning this wire issued and rebuilds a foreign turn canonically" do
    server, http, client = xiaomimimo_wire_chat do |_request|
      {content_type: "application/json", body: xiaomimimo_wire_unary_body}
    end

    own = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.user("plan"),
        xiaomimimo_wire_reasoning_message("tool planning", "xiaomimimo", "done"),
        Crig::Completion::Message.user("continue"),
      ],
    )
    client.completion_model(Crig::Providers::XiaomiMimo::MIMO_V2_PRO).completion(own)
    server.requests.last["messages"].as_a[1]["reasoning_content"].as_s.should eq("tool planning")

    foreign = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.user("plan"),
        xiaomimimo_wire_reasoning_message("openai thought", "openai", "done"),
        Crig::Completion::Message.user("continue"),
      ],
    )
    client.completion_model(Crig::Providers::XiaomiMimo::MIMO_V2_PRO).completion(foreign)
    # The dialect quotes its reasoning field on every assistant message, and a
    # foreign turn replays its canonical text.
    foreign_message = server.requests.last["messages"].as_a[1]
    foreign_message["content"].should eq(JSON::Any.new("openai thoughtdone"))
    foreign_message["reasoning_content"].should eq(JSON::Any.new(""))
    http.close
  end

  it "streams text with the terminal record the reply built" do
    server, http, client = xiaomimimo_wire_chat do |_request|
      {
        content_type: "text/event-stream",
        body:         <<-SSE,
data: {"id":"chatcmpl-mimo-stream","model":"mimo-v2-pro","object":"chat.completion.chunk","choices":[{"index":0,"delta":{"content":"hello "}}]}

data: {"id":"chatcmpl-mimo-stream","model":"mimo-v2-pro","object":"chat.completion.chunk","choices":[{"index":0,"delta":{"content":"world"},"finish_reason":"stop"}],"usage":{"prompt_tokens":2,"completion_tokens":2,"total_tokens":4}}

data: [DONE]


SSE
      }
    end

    response = client.completion_model(Crig::Providers::XiaomiMimo::MIMO_V2_PRO)
      .stream(Crig::Completion::Request::CompletionRequest.new(
        chat_history: [Crig::Completion::Message.user("hi")],
      ))
    items = [] of Crig::StreamedAssistantContent(Crig::Client::FinalCompletionResponse)
    response.each_item { |item| items << item }

    items.select(&.kind.text?).map(&.text.not_nil!.text).should eq(["hello ", "world"])
    response.stream_final.try(&.response_id).should eq("chatcmpl-mimo-stream")

    final = response.stream_final.not_nil!
    # The stream's `raw` is the `chat.completion` body a unary reply is.
    final.raw["object"].as_s.should eq("chat.completion")
    final.raw["choices"][0]["finish_reason"].as_s.should eq("stop")
    final.usage.input_tokens.should eq(2)
    final.response_id.should eq("chatcmpl-mimo-stream")

    posted = server.requests.first
    posted["stream"].as_bool.should be_true
    posted["stream_options"]["include_usage"].should be_true
    http.close
  end
end

describe Crig::Providers::XiaomiMimo::Client do
  it "reads the dialect's base-URL override from the environment" do
    api_key = ENV["XIAOMI_MIMO_API_KEY"]?
    api_base = ENV["XIAOMI_MIMO_API_BASE"]?

    ENV["XIAOMI_MIMO_API_KEY"] = "env-key"
    ENV["XIAOMI_MIMO_API_BASE"] = "http://127.0.0.1:9999/v1"

    client = Crig::Providers::XiaomiMimo::Client.from_env
    client.api_key.should eq("env-key")
    client.base_url.should eq("http://127.0.0.1:9999/v1")
  ensure
    if api_key
      ENV["XIAOMI_MIMO_API_KEY"] = api_key
    else
      ENV.delete("XIAOMI_MIMO_API_KEY")
    end

    if api_base
      ENV["XIAOMI_MIMO_API_BASE"] = api_base
    else
      ENV.delete("XIAOMI_MIMO_API_BASE")
    end
  end

  it "falls back to the vendor endpoint when the override is unset" do
    api_key = ENV["XIAOMI_MIMO_API_KEY"]?
    api_base = ENV["XIAOMI_MIMO_API_BASE"]?

    ENV["XIAOMI_MIMO_API_KEY"] = "env-key"
    ENV.delete("XIAOMI_MIMO_API_BASE")

    Crig::Providers::XiaomiMimo::Client.from_env.base_url
      .should eq(Crig::Providers::XiaomiMimo::XIAOMI_MIMO_API_BASE_URL)
  ensure
    if api_key
      ENV["XIAOMI_MIMO_API_KEY"] = api_key
    else
      ENV.delete("XIAOMI_MIMO_API_KEY")
    end

    if api_base
      ENV["XIAOMI_MIMO_API_BASE"] = api_base
    else
      ENV.delete("XIAOMI_MIMO_API_BASE")
    end
  end
end
