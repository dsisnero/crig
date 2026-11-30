require "../../spec_helper"

describe Crig::Providers::Mira do
  it "constructs the shared client on the pinned Mira dialect" do
    client = Crig::Providers::Mira.new("dummy-key")
    client.should be_a(Crig::Providers::OpenAI::CompletionsClient)
    client.config.dialect.should eq(Crig::Providers::OpenAI::Wire::Dialects::MIRA)
    client.api_key.token.should eq("dummy-key")
    client.base_url.should eq("https://api.mira.network")
    Crig::Providers::Mira::PROVIDER_NAME.should eq("mira")
    client.completion("model").wire.describe.name.should eq("mira")
    client.chat("model").wire.describe.name.should eq("mira")
    client.responses("model").wire.describe.name.should eq("mira")
  end

  it "constructs the shared client from Mira's credential environment" do
    previous = ENV["MIRA_API_KEY"]?
    begin
      ENV["MIRA_API_KEY"] = "mira-env-key"
      client = Crig::Providers::Mira.from_env
      client.config.dialect.name.should eq("mira")
      client.api_key.token.should eq("mira-env-key")
    ensure
      if previous
        ENV["MIRA_API_KEY"] = previous
      else
        ENV.delete("MIRA_API_KEY")
      end
    end
  end

  it "executes sync and streaming mira completions" do
    seen = [] of {String, JSON::Any, String}
    http_server = HTTP::Server.new do |context|
      body = context.request.body.try(&.gets_to_end) || ""
      seen << {context.request.path, JSON.parse(body), context.request.headers["Accept"]? || ""}
      context.response.status_code = 200

      if context.request.headers["Accept"]? == "text/event-stream"
        context.response.content_type = "text/event-stream"
        context.response.print <<-SSE
data: {"id":"chatcmpl-stream","model":"mira-1","choices":[{"index":0,"delta":{"role":"assistant","content":"Hello"}}]}

data: {"id":"chatcmpl-stream","model":"mira-1","choices":[{"index":0,"delta":{"content":" world"},"finish_reason":"stop"}],"usage":{"prompt_tokens":4,"completion_tokens":5,"total_tokens":9}}

data: [DONE]


SSE
      else
        context.response.content_type = "application/json"
        context.response.print %({"id":"resp_1","object":"chat.completion","created":1,"model":"mira-1","choices":[{"message":{"role":"assistant","content":"Hello sync"},"finish_reason":"stop","index":0}],"usage":{"prompt_tokens":3,"completion_tokens":4,"total_tokens":7}})
      end
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::OpenAI::OpenAIConfig.with_key(Crig::Providers::OpenAI::Wire::Dialects::MIRA, "test-key").with_base_url("http://127.0.0.1:#{address.port}").client
    model = client.completion("mira-1")
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hello").build

    sync_response = model.call(request)
    stream_response = model.stream(request).finish
    sync_response.choice.first.should eq(Crig::Completion::AssistantContent.text("Hello sync"))
    stream_response.choice.first.text.try(&.text).should eq("Hello world")
    stream_response.usage.output_tokens.should eq(5)
    seen[0][0].should eq("/v1/chat/completions")
    seen[0][1].as_h.has_key?("stream").should be_false
    seen[1][2].should eq("text/event-stream")
    seen[1][1]["stream"].as_bool.should be_true

    http_server.close
  end
end

describe Crig::Providers::Moonshot do
  it "constructs shared OpenAI and Anthropic clients with pinned defaults" do
    client = Crig::Providers::Moonshot.new("key")
    messages = Crig::Providers::Moonshot.anthropic_new("key")
    client.should be_a(Crig::Providers::OpenAI::CompletionsClient)
    messages.should be_a(Crig::Providers::Anthropic::Client)
    client.base_url.should eq("https://api.moonshot.ai/v1")
    messages.base_url.should eq("https://api.moonshot.ai/anthropic")
    client.api_key.token.should eq("key")
    messages.api_key.token.should eq("key")
    messages.config.dialect.name.should eq("moonshot")
  end

  it "selects regions through configuration and exports the vendor constants" do
    provider = Crig::Providers::Moonshot
    Crig::Providers::Moonshot::GLOBAL_API_BASE_URL.should eq("https://api.moonshot.ai/v1")
    Crig::Providers::Moonshot::CHINA_API_BASE_URL.should eq("https://api.moonshot.cn/v1")
    Crig::Providers::Moonshot::ANTHROPIC_API_BASE_URL.should eq("https://api.moonshot.ai/anthropic")
    Crig::Providers::Moonshot::CHINA_ANTHROPIC_API_BASE_URL.should eq("https://api.moonshot.cn/anthropic")
    global = provider.new("key")
    china = Crig::Providers::OpenAI::OpenAIConfig.with_key(Crig::Providers::OpenAI::Wire::Dialects::MOONSHOT_CHINA, "key").client
    china.base_url.should eq(Crig::Providers::Moonshot::CHINA_API_BASE_URL)
    global.config.dialect.name.should eq(china.config.dialect.name)
    messages = provider.anthropic_new("key").config.with_base_url(Crig::Providers::Moonshot::CHINA_ANTHROPIC_API_BASE_URL).client
    messages.base_url.should eq("https://api.moonshot.cn/anthropic")
    messages.config.dialect.name.should eq("moonshot")
  end

  it "reads each format's own environment override without cross-format fallback" do
    previous = {} of String => String?
    %w[MOONSHOT_API_KEY MOONSHOT_API_BASE MOONSHOT_ANTHROPIC_API_BASE].each { |key| previous[key] = ENV[key]? }
    begin
      ENV["MOONSHOT_API_KEY"] = "env-key"
      ENV["MOONSHOT_API_BASE"] = "https://china-proxy.invalid/v1"
      ENV.delete("MOONSHOT_ANTHROPIC_API_BASE")
      Crig::Providers::Moonshot.from_env.base_url.should eq("https://china-proxy.invalid/v1")
      Crig::Providers::Moonshot.anthropic_from_env.base_url.should eq("https://api.moonshot.ai/anthropic")
      ENV["MOONSHOT_ANTHROPIC_API_BASE"] = "https://messages-proxy.invalid/anthropic/v1/messages"
      client = Crig::Providers::Moonshot.anthropic_from_env
      client.base_url.should eq("https://messages-proxy.invalid/anthropic")
      client.config.dialect.name.should eq("moonshot")
      client.api_key.token.should eq("env-key")
    ensure
      previous.each do |key, value|
        if value
          ENV[key] = value
        else
          ENV.delete(key)
        end
      end
    end
  end

  it "preserves configured Anthropic dialect version and betas through the shared client" do
    config = Crig::Providers::Moonshot.anthropic_new("key").config.with_version("2023-06-01").with_beta("configured-beta")
    client = Crig::Providers::Anthropic::Client.from_config(config)
    client.config.dialect.should eq(Crig::Providers::Anthropic::Wire::Dialects::MOONSHOT)
    client.config.betas.should eq(["configured-beta"])
    wire = client.completion(Crig::Providers::Moonshot::KIMI_K3).wire
    wire.describe.name.should eq("moonshot")
    wire.describe.api.should eq("anthropic.messages")
  end

  it "sends both native formats with their own routes credentials and origins" do
    seen = [] of {String, String?, String?, JSON::Any}
    http = HTTP::Server.new do |context|
      body = JSON.parse(context.request.body.try(&.gets_to_end) || "{}")
      seen << {context.request.path, context.request.headers["Authorization"]?, context.request.headers["x-api-key"]?, body}
      context.response.content_type = "application/json"
      if context.request.path == "/v1/chat/completions"
        context.response.print(%({"id":"chat-1","object":"chat.completion","model":"reported","choices":[{"index":0,"message":{"role":"assistant","content":"chat"},"finish_reason":"stop"}]}))
      else
        context.response.print(%({"id":"msg-1","type":"message","role":"assistant","model":"reported","content":[{"type":"text","text":"messages"}],"stop_reason":"end_turn","usage":{"input_tokens":2,"output_tokens":1}}))
      end
    end
    address = http.bind_tcp("127.0.0.1", 0)
    spawn { http.listen }
    root = "http://127.0.0.1:#{address.port}"
    chat = Crig::Providers::Moonshot.new("chat-key").config.with_base_url(root + "/v1").client
    messages = Crig::Providers::Moonshot.anthropic_new("messages-key").config.with_base_url(root + "/anthropic").client
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("q").build
    answer = chat.completion("effective").call(request)
    reply = messages.completion("effective").call(request)
    answer.choice.first.text.try(&.text).should eq("chat")
    reply.choice.first.text.try(&.text).should eq("messages")
    [answer, reply].each do |response|
      response.origin.provider.should eq("moonshot")
      response.origin.model.should eq("effective")
      response.origin.response_model.should eq("reported")
    end
    seen.map(&.[0]).should eq(["/v1/chat/completions", "/anthropic/v1/messages"])
    seen[0][1].should eq("Bearer chat-key")
    seen[0][2].should be_nil
    seen[1][1].should be_nil
    seen[1][2].should eq("messages-key")
    seen[1][3]["max_tokens"].as_i.should eq(4096)
    http.close
  end
end

describe Crig::Providers::XiaomiMimo do
  it "supports client initialization and builders" do
    client = Crig::Providers::XiaomiMimo::Client.new("dummy-key")
    built = Crig::Providers::XiaomiMimo::Client.builder.api_key("dummy-key").build

    client.api_key.should eq("dummy-key")
    built.api_key.should eq("dummy-key")
    built.base_url.should eq(Crig::Providers::XiaomiMimo::XIAOMI_MIMO_API_BASE_URL)
  end

  # The typed request's cells (shared body, steering/refusal, sync and streaming
  # bodies, credential) moved to `xiaomimimo_wire_model_spec.cr` when the model
  # switched onto the v0.43 wire.

  it "supports anthropic client initialization" do
    anthropic = Crig::Providers::XiaomiMimo::AnthropicClientBuilder.new("dummy-key").build
    anthropic.inner.api_key.token.should eq("dummy-key")
    anthropic.inner.base_url.should eq(
      Crig::Providers::Anthropic.normalize_anthropic_base_url(
        Crig::Providers::XiaomiMimo::ANTHROPIC_API_BASE_URL
      )
    )
  end

  it "normalizes openai bases to anthropic bases" do
    Crig::Providers::XiaomiMimo.normalize_anthropic_base_url(
      Crig::Providers::XiaomiMimo::XIAOMI_MIMO_API_BASE_URL
    ).should eq(Crig::Providers::XiaomiMimo::ANTHROPIC_API_BASE_URL)

    Crig::Providers::XiaomiMimo.normalize_anthropic_base_url(
      "https://proxy.example.com/v1"
    ).should eq("https://proxy.example.com/anthropic/v1")
  end

  it "normalize preserves existing anthropic base" do
    Crig::Providers::XiaomiMimo.normalize_anthropic_base_url(
      Crig::Providers::XiaomiMimo::ANTHROPIC_API_BASE_URL
    ).should eq(Crig::Providers::XiaomiMimo::ANTHROPIC_API_BASE_URL)
  end

  it "anthropic primary override wins" do
    result = Crig::Providers::XiaomiMimo.resolve_anthropic_base_override(
      "https://primary.example.com/anthropic/v1",
      Crig::Providers::XiaomiMimo::XIAOMI_MIMO_API_BASE_URL,
    )
    result.should eq("https://primary.example.com/anthropic/v1")
  end
end

describe Crig::Providers::MiniMax do
  it "supports client initialization and builders" do
    client = Crig::Providers::MiniMax::Client.new("dummy-key")
    built = Crig::Providers::MiniMax::Client.builder.api_key("dummy-key").build

    client.api_key.should eq("dummy-key")
    built.api_key.should eq("dummy-key")
    built.base_url.should eq(Crig::Providers::MiniMax::GLOBAL_API_BASE_URL)

    # Anthropic-compatible client
    anthropic = Crig::Providers::MiniMax::AnthropicClientBuilder.new("dummy-key").build
    anthropic.inner.api_key.token.should eq("dummy-key")
    anthropic.inner.base_url.should eq(Crig::Providers::Anthropic.normalize_anthropic_base_url(Crig::Providers::MiniMax::GLOBAL_ANTHROPIC_API_BASE_URL))
  end

  it "supports global and china entrypoints" do
    global = Crig::Providers::MiniMax::Client.builder.api_key("key").global.build
    china = Crig::Providers::MiniMax::Client.builder.api_key("key").china.build

    global.base_url.should eq(Crig::Providers::MiniMax::GLOBAL_API_BASE_URL)
    china.base_url.should eq(Crig::Providers::MiniMax::CHINA_API_BASE_URL)

    # Anthropic entrypoints
    anthropic_global = Crig::Providers::MiniMax::AnthropicClientBuilder.new("key").global.build
    anthropic_china = Crig::Providers::MiniMax::AnthropicClientBuilder.new("key").china.build

    anthropic_global.inner.base_url.should eq(Crig::Providers::Anthropic.normalize_anthropic_base_url(Crig::Providers::MiniMax::GLOBAL_ANTHROPIC_API_BASE_URL))
    anthropic_china.inner.base_url.should eq(Crig::Providers::Anthropic.normalize_anthropic_base_url(Crig::Providers::MiniMax::CHINA_ANTHROPIC_API_BASE_URL))
  end

  it "normalizes openai bases to anthropic bases" do
    Crig::Providers::MiniMax.normalize_anthropic_base_url(Crig::Providers::MiniMax::GLOBAL_API_BASE_URL)
      .should eq(Crig::Providers::MiniMax::GLOBAL_ANTHROPIC_API_BASE_URL)
    Crig::Providers::MiniMax.normalize_anthropic_base_url(Crig::Providers::MiniMax::CHINA_API_BASE_URL)
      .should eq(Crig::Providers::MiniMax::CHINA_ANTHROPIC_API_BASE_URL)
    Crig::Providers::MiniMax.normalize_anthropic_base_url("https://proxy.example.com/v1")
      .should eq("https://proxy.example.com/anthropic")
  end

  it "normalize preserves existing anthropic base" do
    Crig::Providers::MiniMax.normalize_anthropic_base_url(Crig::Providers::MiniMax::CHINA_ANTHROPIC_API_BASE_URL)
      .should eq(Crig::Providers::MiniMax::CHINA_ANTHROPIC_API_BASE_URL)
  end

  it "anthropic primary override wins" do
    result = Crig::Providers::MiniMax.resolve_anthropic_base_override(
      "https://primary.example.com/anthropic",
      Crig::Providers::MiniMax::CHINA_API_BASE_URL,
    )
    result.should eq("https://primary.example.com/anthropic")
  end

  # The typed request's cells (shared body, specific tool choice) moved to
  # `minimax_wire_model_spec.cr` when the model switched onto the v0.43 wire.
end

describe Crig::Providers::ZAI do
  it "supports client initialization and builders" do
    client = Crig::Providers::ZAI::Client.new("dummy-key")
    built = Crig::Providers::ZAI::Client.builder.api_key("dummy-key").build

    client.api_key.should eq("dummy-key")
    built.api_key.should eq("dummy-key")
    built.base_url.should eq(Crig::Providers::ZAI::GENERAL_API_BASE_URL)

    # Anthropic-compatible client
    anthropic = Crig::Providers::ZAI::AnthropicClientBuilder.new("dummy-key").build
    anthropic.inner.api_key.token.should eq("dummy-key")
    anthropic.inner.base_url.should eq(Crig::Providers::Anthropic.normalize_anthropic_base_url(Crig::Providers::ZAI::ANTHROPIC_API_BASE_URL))
  end

  it "supports general and coding entrypoints" do
    general = Crig::Providers::ZAI::Client.builder.api_key("key").general.build
    coding = Crig::Providers::ZAI::Client.builder.api_key("key").coding.build

    general.base_url.should eq(Crig::Providers::ZAI::GENERAL_API_BASE_URL)
    coding.base_url.should eq(Crig::Providers::ZAI::CODING_API_BASE_URL)

    # Anthropic entrypoints
    anthropic_general = Crig::Providers::ZAI::AnthropicClientBuilder.new("key").general.build
    anthropic_coding = Crig::Providers::ZAI::AnthropicClientBuilder.new("key").coding.build

    anthropic_general.inner.base_url.should eq(Crig::Providers::Anthropic.normalize_anthropic_base_url(Crig::Providers::ZAI::ANTHROPIC_API_BASE_URL))
    anthropic_coding.inner.base_url.should eq(Crig::Providers::Anthropic.normalize_anthropic_base_url(Crig::Providers::ZAI::ANTHROPIC_API_BASE_URL))
  end

  it "normalizes openai style bases to anthropic base" do
    Crig::Providers::ZAI.normalize_anthropic_base_url(Crig::Providers::ZAI::GENERAL_API_BASE_URL)
      .should eq(Crig::Providers::ZAI::ANTHROPIC_API_BASE_URL)
    Crig::Providers::ZAI.normalize_anthropic_base_url(Crig::Providers::ZAI::CODING_API_BASE_URL)
      .should eq(Crig::Providers::ZAI::ANTHROPIC_API_BASE_URL)
    Crig::Providers::ZAI.normalize_anthropic_base_url("https://proxy.example.com/api/paas/v4")
      .should eq("https://proxy.example.com/api/anthropic")
    Crig::Providers::ZAI.normalize_anthropic_base_url("https://proxy.example.com/api/coding/paas/v4")
      .should eq("https://proxy.example.com/api/anthropic")
  end

  it "normalize preserves existing anthropic base" do
    Crig::Providers::ZAI.normalize_anthropic_base_url("https://proxy.example.com/api/anthropic")
      .should eq("https://proxy.example.com/api/anthropic")
  end

  it "anthropic primary override wins" do
    result = Crig::Providers::ZAI.resolve_anthropic_base_override(
      "https://primary.example.com/api/anthropic",
      Crig::Providers::ZAI::GENERAL_API_BASE_URL,
    )
    result.should eq("https://primary.example.com/api/anthropic")
  end

  # The typed request's cell (shared body, preamble, tools) moved to
  # `zai_wire_model_spec.cr` when the model switched onto the v0.43 wire.
end

describe Crig::Providers::VoyageAI do
  it "supports client initialization and builders" do
    client = Crig::Providers::VoyageAI::Client.new("dummy-key")
    built = Crig::Providers::VoyageAI::Client.builder.api_key("dummy-key").build

    client.api_key.token.should eq("dummy-key")
    built.api_key.token.should eq("dummy-key")
  end

  it "infers model dimensions" do
    Crig::Providers::VoyageAI.model_dimensions_from_identifier(Crig::Providers::VoyageAI::VOYAGE_CODE_2).should eq(1536)
    Crig::Providers::VoyageAI.model_dimensions_from_identifier(Crig::Providers::VoyageAI::VOYAGE_3_5).should eq(1024)
    Crig::Providers::VoyageAI.model_dimensions_from_identifier("unknown").should be_nil
  end

  it "executes voyage embeddings and validates response length" do
    seen = [] of JSON::Any
    http_server = HTTP::Server.new do |context|
      body = context.request.body.try(&.gets_to_end) || ""
      seen << JSON.parse(body)
      context.response.status_code = 200
      context.response.content_type = "application/json"
      context.response.print %({
        "object":"list",
        "data":[
          {"object":"embedding","embedding":[0.1,0.2],"index":0},
          {"object":"embedding","embedding":[0.3,0.4],"index":1}
        ],
        "model":"voyage-3.5",
        "usage":{"prompt_tokens":4,"total_tokens":4}
      })
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::VoyageAI::Client.new("test-key", "http://127.0.0.1:#{address.port}/v1")
    model = client.embedding_model(Crig::Providers::VoyageAI::VOYAGE_3_5)
    embeddings = model.embed_texts(["alpha", "beta"])

    model.ndims.should eq(1024)
    embeddings.map(&.document).should eq(["alpha", "beta"])
    embeddings.map(&.vec).should eq([[0.1, 0.2], [0.3, 0.4]])
    seen.first["model"].as_s.should eq(Crig::Providers::VoyageAI::VOYAGE_3_5)
    seen.first["input"].as_a.map(&.as_s).should eq(["alpha", "beta"])

    http_server.close
  end

  it "sends configured embedding request options" do
    seen = [] of JSON::Any
    http_server = HTTP::Server.new do |context|
      seen << JSON.parse(context.request.body.try(&.gets_to_end) || "")
      context.response.status_code = 200
      context.response.content_type = "application/json"
      context.response.print %({"object":"list","data":[{"object":"embedding","embedding":[0.1,0.2],"index":0}],"model":"voyage-3-large","usage":{"prompt_tokens":1,"total_tokens":1}})
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::VoyageAI::Client.new("test-key", "http://127.0.0.1:#{address.port}/v1")
    client.embedding_model(Crig::Providers::VoyageAI::VOYAGE_3_LARGE)
      .with_options(Crig::Providers::VoyageAI::EmbeddingOptions.new(input_type: "document", truncation: true, output_dimension: 256))
      .embed_texts(["doc"])

    seen.first["input_type"].as_s.should eq("document")
    seen.first["truncation"].as_bool.should be_true
    seen.first["output_dimension"].as_i.should eq(256)
    seen.first["output_dtype"]?.should be_nil
    http_server.close
  end
end

describe Crig::Providers::OpenAI::Chat::Streaming do
  it "deserializes a streaming function" do
    function = Crig::Providers::OpenAI::Chat::Streaming::Function.from_json(%({"name":"get_weather","arguments":"{\\"location\\":\\"Paris\\"}"}))

    function.name.should eq("get_weather")
    function.arguments.should eq(%({"location":"Paris"}))
  end

  it "deserializes a streaming tool call" do
    tool_call = Crig::Providers::OpenAI::Chat::Streaming::ToolCall.from_json(%({
      "index":0,
      "id":"call_abc123",
      "function":{"name":"get_weather","arguments":"{\\"city\\":\\"London\\"}"}
    }))

    tool_call.index.should eq(0)
    tool_call.id.should eq("call_abc123")
    tool_call.function.name.should eq("get_weather")
  end

  it "deserializes a partial streaming tool call" do
    tool_call = Crig::Providers::OpenAI::Chat::Streaming::ToolCall.from_json(%({
      "index":0,
      "id":null,
      "function":{"name":null,"arguments":"Paris"}
    }))

    tool_call.index.should eq(0)
    tool_call.id.should be_nil
    tool_call.function.name.should be_nil
    tool_call.function.arguments.should eq("Paris")
  end

  it "deserializes a streaming delta with tool calls" do
    delta = Crig::Providers::OpenAI::Chat::Streaming::Delta.from_json_value(JSON.parse(%({
      "content":null,
      "tool_calls":[{"index":0,"id":"call_xyz","function":{"name":"search","arguments":""}}]
    })))

    delta.content.should be_nil
    delta.tool_calls.size.should eq(1)
    delta.tool_calls.first.id.should eq("call_xyz")
  end

  it "deserializes a streaming chunk" do
    chunk = Crig::Providers::OpenAI::Chat::Streaming::CompletionChunk.from_json_value(JSON.parse(%({
      "choices":[{"delta":{"content":"Hello","tool_calls":[]}}],
      "usage":{"prompt_tokens":10,"completion_tokens":5,"total_tokens":15}
    })))

    chunk.choices.size.should eq(1)
    chunk.choices.first.delta.content.should eq("Hello")
    chunk.usage.should_not be_nil
  end

  it "deserializes multiple tool call deltas across chunks" do
    start_chunk = Crig::Providers::OpenAI::Chat::Streaming::CompletionChunk.from_json_value(JSON.parse(%({
      "choices":[{"delta":{"content":null,"tool_calls":[{"index":0,"id":"call_123","function":{"name":"get_weather","arguments":""}}]}}],
      "usage":null
    })))
    chunk1 = Crig::Providers::OpenAI::Chat::Streaming::CompletionChunk.from_json_value(JSON.parse(%({
      "choices":[{"delta":{"content":null,"tool_calls":[{"index":0,"id":null,"function":{"name":null,"arguments":"{\\"loc"}}]}}],
      "usage":null
    })))
    chunk2 = Crig::Providers::OpenAI::Chat::Streaming::CompletionChunk.from_json_value(JSON.parse(%({
      "choices":[{"delta":{"content":null,"tool_calls":[{"index":0,"id":null,"function":{"name":null,"arguments":"ation\\":\\"NYC\\"}"}}]}}],
      "usage":null
    })))

    start_chunk.choices.first.delta.tool_calls.first.function.name.should eq("get_weather")
    chunk1.choices.first.delta.tool_calls.first.function.arguments.should eq("{\"loc")
    chunk2.choices.first.delta.tool_calls.first.function.arguments.should eq("ation\":\"NYC\"}")
  end

  it "parses finish reasons including unknown values" do
    Crig::Providers::OpenAI::Chat::Streaming::FinishReason.from_string("tool_calls").tool_calls?.should be_true
    other = Crig::Providers::OpenAI::Chat::Streaming::FinishReason.from_string("function_call")

    other.kind.other?.should be_true
    other.value.should eq("function_call")
  end
end

describe Crig::Providers::ChatGPT do
  it "supports client initialization with access token" do
    client = Crig::Providers::ChatGPT::Client.new("test-token")
    client.access_token.should eq("test-token")
    client.base_url.should eq(Crig::Providers::ChatGPT::CHATGPT_API_BASE_URL)
  end

  it "builds client through builder" do
    built = Crig::Providers::ChatGPT::Client.builder
      .access_token("token-123")
      .account_id("acct-456")
      .originator("test-rig")
      .build

    built.access_token.should eq("token-123")
    built.account_id.should eq("acct-456")
    built.ext.originator.should eq("test-rig")
  end

  it "exposes all model constants" do
    Crig::Providers::ChatGPT::GPT_5_4.should eq("gpt-5.4")
    Crig::Providers::ChatGPT::GPT_5_4_PRO.should eq("gpt-5.4-pro")
    Crig::Providers::ChatGPT::GPT_5_3_CODEX.should eq("gpt-5.3-codex")
    Crig::Providers::ChatGPT::GPT_5_3_CHAT_LATEST.should eq("gpt-5.3-chat-latest")
  end

  it "builds a completion model through the client" do
    client = Crig::Providers::ChatGPT::Client.new("test-token")
    model = client.completion_model(Crig::Providers::ChatGPT::GPT_5_4)

    model.should be_a(Crig::Providers::ChatGPT::ResponsesCompletionModel)
    model.model.should eq(Crig::Providers::ChatGPT::GPT_5_4)
  end
end

describe Crig::Providers::Copilot do
  it "derives the trusted API endpoint from a Copilot proxy token" do
    client = Crig::Providers::Copilot::Client.new(
      "tid=1;proxy-ep=proxy.individual.githubcopilot.com;exp=2",
    )

    client.base_url.should eq("https://api.individual.githubcopilot.com")
  end

  it "rejects unsafe token-derived proxy endpoints" do
    client = Crig::Providers::Copilot::Client.new(
      "tid=1;proxy-ep=http://proxy.individual.githubcopilot.com;exp=2",
    )

    client.base_url.should eq(Crig::Providers::Copilot::GITHUB_COPILOT_API_BASE_URL)
  end

  it "defaults completion intent to panel and supports edits" do
    model = Crig::Providers::Copilot::Client.new("token").completion_model("gpt-4o")

    model.intent.should eq(Crig::Providers::Copilot::Intent::Panel)
    model.with_edits_intent.intent.should eq(Crig::Providers::Copilot::Intent::Edits)
    model.with_edits_intent.with_panel_intent.intent.should eq(Crig::Providers::Copilot::Intent::Panel)
  end

  it "normalizes a Copilot Responses API completion instead of returning raw JSON" do
    http_server = HTTP::Server.new do |context|
      context.response.content_type = "application/json"
      context.response.print(%({"id":"resp_123","object":"response","created_at":1700000000,"status":"completed","error":null,"incomplete_details":null,"instructions":null,"max_output_tokens":null,"model":"gpt-5.3-codex","usage":{"input_tokens":4,"output_tokens":3,"total_tokens":7},"output":[{"type":"message","id":"msg_123","role":"assistant","status":"completed","content":[{"type":"output_text","text":"hello"}]}],"tools":[]}))
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    response = Crig::Providers::Copilot::Client.new("token", "http://127.0.0.1:#{address.port}")
      .completion_model(Crig::Providers::Copilot::GPT_5_3_CODEX)
      .completion(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build)

    response.choice.first.text.not_nil!.text.should eq("hello")
    response.raw_response["id"].as_s.should eq("resp_123")
    http_server.close
  end

  it "carries a Copilot streaming request ID into the terminal record" do
    http_server = HTTP::Server.new do |context|
      context.response.headers["x-request-id"] = "req-copilot"
      context.response.content_type = "text/event-stream"
      context.response.print("data: {\"choices\":[{\"delta\":{\"content\":\"hello\"},\"finish_reason\":\"stop\"}]}\n\ndata: [DONE]\n\n")
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    stream = Crig::Providers::Copilot::Client.new("token", "http://127.0.0.1:#{address.port}")
      .completion_model("gpt-4o")
      .stream(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build)
    stream.each_item { |_item| }

    # The wire's terminal record is where the reply's transport id surfaces.
    stream.stream_final.not_nil!.provider_request_id.should eq("req-copilot")
    http_server.close
  end

  it "supports client initialization with access token" do
    client = Crig::Providers::Copilot::Client.new("test-token")
    client.access_token.should eq("test-token")
    client.base_url.should eq(Crig::Providers::Copilot::GITHUB_COPILOT_API_BASE_URL)
  end

  it "builds client through builder" do
    built = Crig::Providers::Copilot::Client.builder
      .access_token("gh-token")
      .base_url("https://custom.copilot.com")
      .build

    built.access_token.should eq("gh-token")
    built.base_url.should eq("https://custom.copilot.com")
  end

  it "exposes embedding models" do
    client = Crig::Providers::Copilot::Client.new("test-token")
    emb = client.embedding_model(Crig::Providers::Copilot::TEXT_EMBEDDING_3_SMALL)

    emb.should be_a(Crig::Providers::Copilot::EmbeddingModel)
    emb.model.should eq(Crig::Providers::Copilot::TEXT_EMBEDDING_3_SMALL)
  end

  it "exposes all model constants" do
    Crig::Providers::Copilot::GPT_4O.should eq("gpt-4o")
    Crig::Providers::Copilot::CLAUDE_SONNET_4.should eq("claude-sonnet-4")
    Crig::Providers::Copilot::GEMINI_3_FLASH.should eq("gemini-3-flash-preview")
    Crig::Providers::Copilot::O3_MINI.should eq("o3-mini")
    Crig::Providers::Copilot::TEXT_EMBEDDING_3_LARGE.should eq("text-embedding-3-large")
  end
end
