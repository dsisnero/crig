require "../../../support/ollama_native"

private def ollama_request_body(model : String, request : Crig::Completion::Request::CompletionRequest)
  OllamaNative.sent(request, OllamaNative.wire(model))
end

private def ollama_unprepared_messages(message : Crig::Completion::Message)
  request = Crig::Completion::Request::CompletionRequest.new(chat_history: [message])
  encoded = OllamaNative.wire.encode(request, Crig::Wire::Mode::Unary)
  JSON.parse(String.new(encoded.body.bytes || raise "body"))["messages"].as_a
end

describe Crig::Providers::Ollama do
  it "supports the unauthenticated default and configured client builder" do
    Crig::Providers::Ollama::Client.new.base_url.should eq("http://localhost:11434")
    client = Crig::Providers::Ollama::Client.builder.base_url("http://daemon.test").api_key("key").build
    client.config.api_key.expose.should eq("key")
    client.base_url.should eq("http://daemon.test")
  end

  it "encodes tool names, descriptions and complete schemas on the actual native body" do
    tool = Crig::Completion::ToolDefinition.new("get_current_weather", "Get the current weather for a location", JSON.parse(%({"type":"object","properties":{"location":{"type":"string"},"format":{"type":"string","enum":["celsius","fahrenheit"]}},"required":["location","format"]})))
    request = Crig::Completion::Request::CompletionRequest.new(chat_history: [Crig::Completion::Message.user("hi")], tools: [tool])
    sent = OllamaNative.sent(request)["tools"][0]
    sent["type"].as_s.should eq("function")
    sent["function"]["name"].as_s.should eq(tool.name.to_s)
    sent["function"]["description"].as_s.should eq(tool.description)
    sent["function"]["parameters"].should eq(tool.parameters)
  end

  it "keeps native thinking, visible content and tools through the actual decoder" do
    message = JSON.parse(%({"role":"assistant","content":"Let me check the weather.","thinking":"User wants weather info, I should use the weather tool","images":null,"tool_calls":[{"type":"function","function":{"name":"get_weather","arguments":{"location":"San Francisco"}}}]}))
    response = OllamaNative.decode([OllamaNative.whole(message)])
    OllamaNative.blocks(response).should eq([{"reasoning", "User wants weather info, I should use the weather tool"}, {"text", "Let me check the weather."}])
    response.tool_calls.size.should eq(1)
    response.tool_calls.first.function.name.should eq("get_weather")
    response.tool_calls.first.function.arguments.should eq(JSON.parse(%({"location":"San Francisco"})))
  end

  it "treats empty thinking as absent and retains terminal operational reasons" do
    response = OllamaNative.decode([OllamaNative.whole(JSON.parse(%({"role":"assistant","content":"Response","thinking":""})))])
    OllamaNative.blocks(response).should eq([{"text", "Response"}])
    ["load", "unload"].each do |reason|
      response = OllamaNative.decode([OllamaNative.whole(reason: reason)])
      response.stop.failure?.should be_true
      response.finish_reason.try(&.other).should eq(reason)
    end
  end

  it "extracts think and keep_alive as top-level request params" do
    completion_request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(Crig::Completion::Message.user("What is 2 + 2?")),
      preamble: "You are a helpful assistant.",
      temperature: 0.7,
      max_tokens: 1024,
      additional_params: JSON.parse(%({"think":true,"keep_alive":"-1m","num_ctx":4096}))
    )

    ollama_request = ollama_request_body("qwen3:8b", completion_request)
    serialized = JSON.parse(ollama_request.to_json)

    serialized.should eq(JSON.parse(%({
      "model":"qwen3:8b",
      "messages":[
        {"role":"system","content":"You are a helpful assistant."},
        {"role":"user","content":"What is 2 + 2?"}
      ],
      "stream":false,
      "think":true,
      "keep_alive":"-1m",
      "options":{"temperature":0.7,"num_ctx":4096,"num_predict":1024}
    })))
  end

  it "preserves a false think flag as an explicit top-level parameter" do
    completion_request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(Crig::Completion::Message.user("Hello!")),
      additional_params: JSON.parse(%({"think":false})),
    )

    serialized = JSON.parse(
      ollama_request_body("qwen3:8b", completion_request)
        .to_json,
    )

    serialized["think"].as_bool.should be_false
    serialized.as_h.has_key?("options").should be_false
  end

  it "omits think when omitted so Ollama can use the model default" do
    completion_request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(Crig::Completion::Message.user("Hello!")),
      preamble: "You are a helpful assistant.",
      temperature: 0.5
    )

    ollama_request = ollama_request_body("llama3.2", completion_request)
    serialized = JSON.parse(ollama_request.to_json)

    serialized.should eq(JSON.parse(%({
      "model":"llama3.2",
      "messages":[
        {"role":"system","content":"You are a helpful assistant."},
        {"role":"user","content":"Hello!"}
      ],
      "stream":false,
      "options":{"temperature":0.5}
    })))
  end

  it "serializes output schema into format" do
    completion_request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(Crig::Completion::Message.user("How old is Ollama?")),
      model: "llama3.1",
      output_schema: JSON.parse(%({
        "type":"object",
        "properties":{"age":{"type":"integer"},"available":{"type":"boolean"}},
        "required":["age","available"]
      }))
    )

    ollama_request = ollama_request_body("llama3.1", completion_request)
    serialized = JSON.parse(ollama_request.to_json)

    serialized["format"].should eq(JSON.parse(%({
      "type":"object",
      "properties":{"age":{"type":"integer"},"available":{"type":"boolean"}},
      "required":["age","available"]
    })))
  end

  it "omits format when there is no output schema" do
    completion_request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(Crig::Completion::Message.user("Hello!")),
      model: "llama3.1"
    )

    ollama_request = ollama_request_body("llama3.1", completion_request)
    serialized = JSON.parse(ollama_request.to_json)

    serialized.as_h.has_key?("format").should be_false
  end

  it "extracts think level low param" do
    req = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(Crig::Completion::Message.user("What is 2 + 2?")),
      preamble: "You are a helpful assistant.",
      temperature: 0.7,
      max_tokens: 1024,
      additional_params: JSON.parse(%({"think":"low","keep_alive":"-1m","num_ctx":4096}))
    )
    ollama = ollama_request_body("qwen3:8b", req)
    json = JSON.parse(ollama.to_json)
    json["think"].as_s.should eq("low")
    json["keep_alive"].as_s.should eq("-1m")
    json["options"]["num_ctx"].as_i.should eq(4096)
  end

  it "extracts think level medium param" do
    req = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(Crig::Completion::Message.user("What is 2 + 2?")),
      preamble: "You are a helpful assistant.",
      temperature: 0.7,
      max_tokens: 1024,
      additional_params: JSON.parse(%({"think":"medium","keep_alive":"-1m","num_ctx":4096}))
    )
    ollama = ollama_request_body("qwen3:8b", req)
    json = JSON.parse(ollama.to_json)
    json["think"].as_s.should eq("medium")
  end

  it "extracts think level high param" do
    req = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(Crig::Completion::Message.user("What is 2 + 2?")),
      preamble: "You are a helpful assistant.",
      temperature: 0.7,
      max_tokens: 1024,
      additional_params: JSON.parse(%({"think":"high","keep_alive":"-1m","num_ctx":4096}))
    )
    ollama = ollama_request_body("qwen3:8b", req)
    json = JSON.parse(ollama.to_json)
    json["think"].as_s.should eq("high")
  end

  it "sends raw think exactly as written by the caller" do
    req = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(Crig::Completion::Message.user("What is 2 + 2?")),
      preamble: "You are a helpful assistant.",
      temperature: 0.7,
      max_tokens: 1024,
      additional_params: JSON.parse(%({"think":"ultra","keep_alive":"-1m","num_ctx":4096}))
    )
    ollama_request_body("qwen3:8b", req)["think"].as_s.should eq("ultra")
  end

  it "omits think when no think additional parameter is supplied" do
    req = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(Crig::Completion::Message.user("Hello!")),
      model: "llama3.2",
      preamble: "You are a helpful assistant.",
      temperature: 0.5,
    )

    payload = JSON.parse(ollama_request_body("default", req).to_json)
    payload.as_h.has_key?("think").should be_false
    payload.as_h.has_key?("keep_alive").should be_false
  end

  it "rejects unsupported video content instead of dropping it" do
    video = Crig::Completion::UserContent.video_url("https://example.com/clip.mp4", Crig::Completion::VideoMediaType::MP4)
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(video.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent))
    )

    expect_raises(Crig::EncodeError) do
      ollama_unprepared_messages(message)
    end
  end

  it "rejects URL images instead of silently dropping them" do
    image = Crig::Completion::UserContent.image_url(
      "https://example.com/image.png",
      Crig::Completion::ImageMediaType::PNG,
    )
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(image.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent))
    )

    expect_raises(Crig::EncodeError, /base64/) do
      ollama_unprepared_messages(message)
    end
  end

  it "preserves mixed user-content order around tool results" do
    before = Crig::Completion::UserContent.text("before")
    result = Crig::Completion::UserContent.tool_result("lookup", "ok")
    after = Crig::Completion::UserContent.text("after")
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
        before.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        result.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        after.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
      ])
    )

    converted = ollama_unprepared_messages(message)
    converted.map { |message| message["content"].as_s }.should eq(["before", "ok", "after"])
  end

  it "preserves JSON tool-result payloads" do
    result = Crig::Completion::UserContent.tool_result(
      "lookup",
      Crig::OneOrMany(Crig::Completion::ToolResultContent).one(
        Crig::Completion::ToolResultContent.json(JSON.parse(%({"ok":true})))
      )
    )
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(result.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent))
    )

    ollama_unprepared_messages(message).first["content"].as_s.should eq(%({"ok":true}))
  end

  it "rejects image tool-result content" do
    result = Crig::Completion::UserContent.tool_result(
      "lookup",
      Crig::OneOrMany(Crig::Completion::ToolResultContent).one(
        Crig::Completion::ToolResultContent.image_base64("aGVsbG8=", Crig::Completion::ImageMediaType::PNG)
      )
    )
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(result.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent))
    )

    expect_raises(Crig::EncodeError, /image in a tool result/) do
      ollama_unprepared_messages(message)
    end
  end
end
