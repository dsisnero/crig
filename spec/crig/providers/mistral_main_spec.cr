require "../../spec_helper"
describe Crig::Providers::Mistral do
  it "finalizes raw refusal and image chunks into Mistral wire content" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("ignored")
      .additional_params(JSON.parse(%({
        "messages":[{"role":"user","content":[
          {"type":"refusal","refusal":"I cannot help with that."},
          {"type":"image_url","image_url":{"url":"https://example.com/cat.png"}}
        ]}]
      })))
      .build

    payload = Crig::Providers::Mistral::MistralCompletionRequest.from_request("mistral-small-latest", request).to_json_value

    payload["messages"].as_a.first["content"].should eq(JSON.parse(%([
      {"type":"text","text":"I cannot help with that."},
      {"type":"image_url","image_url":{"url":"https://example.com/cat.png"}}
    ])))
  end

  it "flattens text-only raw content and rejects unsupported raw content" do
    text_request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("ignored")
      .additional_params(JSON.parse(%({"messages":[{"role":"user","content":[
        {"type":"text","text":"First."},{"type":"refusal","refusal":" Second."}
      ]}]})))
      .build
    text_payload = Crig::Providers::Mistral::MistralCompletionRequest.from_request("mistral-small-latest", text_request).to_json_value
    text_payload["messages"].as_a.first["content"].as_s.should eq("First. Second.")

    video_request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("ignored")
      .additional_params(JSON.parse(%({"messages":[{"role":"user","content":[
        {"type":"video_url","video_url":{"url":"data:video/mp4;base64,AAAA"}}
      ]}]})))
      .build
    expect_raises(Crig::Completion::CompletionError, /video_url/) do
      Crig::Providers::Mistral::MistralCompletionRequest.from_request("mistral-small-latest", video_request).to_json_value
    end
  end

  it "is idempotent over already-normalized raw Mistral chunks" do
    parts = JSON.parse(%([
      {"type":"text","text":"Read these."},
      {"type":"image_url","image_url":{"url":"https://example.com/cat.png"}},
      {"type":"input_audio","input_audio":"SUQzBAA="},
      {"type":"document_url","document_url":"data:application/pdf;base64,JVBERi0xLjQK","document_name":"document.pdf"},
      {"type":"file","file_id":"file_123"}
    ]))
    first = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("ignored")
      .additional_params(JSON.parse(%({"messages":[{"role":"user","content":#{parts.to_json}}]})))
      .build
    once = Crig::Providers::Mistral::MistralCompletionRequest.from_request("mistral-small-latest", first).to_json_value["messages"].as_a.first["content"]
    second = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("ignored")
      .additional_params(JSON.parse(%({"messages":[{"role":"user","content":#{once.to_json}}]})))
      .build
    twice = Crig::Providers::Mistral::MistralCompletionRequest.from_request("mistral-small-latest", second).to_json_value["messages"].as_a.first["content"]

    twice.should eq(once)
  end

  it "supports client initialization" do
    client = Crig::Providers::Mistral::Client.new("dummy-key")
    client_from_builder = Crig::Providers::Mistral::Client.builder.api_key("dummy-key").build

    client.api_key.token.should eq("dummy-key")
    client_from_builder.api_key.token.should eq("dummy-key")
    client.base_url.should eq(Crig::Providers::Mistral::MISTRAL_API_BASE_URL)
  end

  it "deserializes completion responses" do
    response = Crig::Providers::Mistral::CompletionResponse.from_json(%(
      {"id":"cmpl-e5cc70bb28c444948073e77776eb30ef","object":"chat.completion","model":"mistral-small-latest","usage":{"prompt_tokens":16,"completion_tokens":34,"total_tokens":50},"created":1702256327,"choices":[{"index":0,"message":{"content":"string","tool_calls":[{"id":"null","type":"function","function":{"name":"string","arguments":"{ }"},"index":0}],"prefix":false,"role":"assistant"},"finish_reason":"stop"}]}
    ))

    response.model.should eq(Crig::Providers::Mistral::MISTRAL_SMALL)
    response.id.should eq("cmpl-e5cc70bb28c444948073e77776eb30ef")
    response.usage.not_nil!.prompt_tokens.should eq(16)
    response.usage.not_nil!.completion_tokens.should eq(34)
    response.usage.not_nil!.total_tokens.should eq(50)
    response.choices.size.should eq(1)
  end

  it "skips assistant reasoning during message conversion" do
    assistant = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.reasoning("hidden").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
      ),
    )

    Crig::Providers::Mistral::Message.from_core_message(assistant).should eq([] of Crig::Providers::Mistral::Message)
  end

  it "preserves assistant text and tool calls when reasoning is present" do
    assistant = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
        Crig::Completion::AssistantContent.reasoning("hidden").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        Crig::Completion::AssistantContent.text("visible").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        Crig::Completion::AssistantContent.tool_call("call_1", "subtract", JSON.parse(%({"x":2,"y":1}))).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
      ])
    )

    converted = Crig::Providers::Mistral::Message.from_core_message(assistant)

    converted.size.should eq(1)
    converted[0].content.should eq("visible")
    converted[0].tool_calls.size.should eq(1)
    converted[0].tool_calls[0].id.should eq("call_1")
    converted[0].tool_calls[0].function.name.should eq("subtract")
    converted[0].tool_calls[0].function.arguments["x"].as_i.should eq(2)
  end

  it "flattens multi-part assistant text in order" do
    assistant = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
        Crig::Completion::AssistantContent.text("Hello, ").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        Crig::Completion::AssistantContent.text("Mistral.").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
      ])
    )

    converted = Crig::Providers::Mistral::Message.from_core_message(assistant)

    converted.size.should eq(1)
    converted.first.content.should eq("Hello, Mistral.")
  end

  it "preserves a specific function tool choice" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
      .tool_choice(Crig::Completion::ToolChoice.specific(["add"]))
      .build

    payload = Crig::Providers::Mistral::MistralCompletionRequest
      .from_request(Crig::Providers::Mistral::MISTRAL_SMALL, request)
      .to_json_value

    payload["tool_choice"]["type"].as_s.should eq("function")
    payload["tool_choice"]["function"]["name"].as_s.should eq("add")
  end

  it "keeps compatible forced choices without a structured response format" do
    required = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
      .tool(Crig::Completion::ToolDefinition.new("add", "Add", JSON.parse(%({"type":"object"}))))
      .tool_choice(Crig::Completion::ToolChoice.required)
      .build
    payload = Crig::Providers::Mistral::MistralCompletionRequest.from_request(Crig::Providers::Mistral::MISTRAL_SMALL, required).to_json_value
    payload["tool_choice"].as_s.should eq("any")
  end

  it "drops stray text from a tagged raw media chunk" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("ignored")
      .additional_params(JSON.parse(%({"messages":[{"role":"user","content":[
        {"type":"image_url","image_url":{"url":"https://example.com/cat.png"},"text":"cat"}
      ]}]})))
      .build
    content = Crig::Providers::Mistral::MistralCompletionRequest.from_request(Crig::Providers::Mistral::MISTRAL_SMALL, request).to_json_value["messages"].as_a.first["content"]
    content.should eq(JSON.parse(%([{"type":"image_url","image_url":{"url":"https://example.com/cat.png"}}])))
  end

  it "rewrites a required tool choice to Mistral's any dialect" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
      .tool_choice(Crig::Completion::ToolChoice.required)
      .build

    payload = Crig::Providers::Mistral::MistralCompletionRequest
      .from_request(Crig::Providers::Mistral::MISTRAL_SMALL, request)
      .to_json_value

    payload["tool_choice"].as_s.should eq("any")
  end

  it "relaxes a forced tool choice beside a structured response format" do
    tool = Crig::Completion::ToolDefinition.new("add", "Add numbers", JSON.parse(%({"type":"object"})))
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
      .tool(tool)
      .tool_choice(Crig::Completion::ToolChoice.required)
      .additional_params(JSON.parse(%({"response_format":{"type":"json_object"}})))
      .build

    payload = Crig::Providers::Mistral::MistralCompletionRequest
      .from_request(Crig::Providers::Mistral::MISTRAL_SMALL, request)
      .to_json_value

    payload["tool_choice"].as_s.should eq("auto")
    payload["response_format"]["type"].as_s.should eq("json_object")
  end

  it "flattens all text fragments in a tool result" do
    result = Crig::Completion::UserContent.tool_result(
      "call_1",
      Crig::OneOrMany(Crig::Completion::ToolResultContent).many([
        Crig::Completion::ToolResultContent.text("first "),
        Crig::Completion::ToolResultContent.text("second"),
      ])
    )
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(result.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent))
    )

    converted = Crig::Providers::Mistral::Message.from_core_message(message)
    converted.first.content.should eq("first second")
  end

  it "rejects unsupported video user content instead of dropping it" do
    video = Crig::Completion::UserContent.video_url("https://example.com/clip.mp4", Crig::Completion::VideoMediaType::MP4)
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(video.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent))
    )

    expect_raises(Crig::Completion::MessageError) do
      Crig::Providers::Mistral::Message.from_core_message(message)
    end
  end

  it "maps a base64 user image to Mistral's image_url chunk" do
    image = Crig::Completion::UserContent.image_base64("aGVsbG8=", Crig::Completion::ImageMediaType::PNG)
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(image.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent))
    )
    request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(message)
    )

    payload = Crig::Providers::Mistral::MistralCompletionRequest
      .from_request(Crig::Providers::Mistral::PIXTRAL_SMALL, request)
      .to_json_value

    payload["messages"][0]["content"].should eq(JSON.parse(%([{
      "type":"image_url","image_url":{"url":"data:image/png;base64,aGVsbG8="}
    }])))
  end

  it "maps base64 user audio to Mistral's input_audio chunk" do
    audio = Crig::Completion::UserContent.audio("c291bmQ=", Crig::Completion::AudioMediaType::WAV)
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(audio.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent))
    )
    request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(message)
    )

    payload = Crig::Providers::Mistral::MistralCompletionRequest
      .from_request(Crig::Providers::Mistral::MISTRAL_SMALL, request)
      .to_json_value

    payload["messages"][0]["content"].should eq(JSON.parse(%([{
      "type":"input_audio","input_audio":"c291bmQ="
    }])))
  end

  it "maps a document file ID to Mistral's top-level file chunk" do
    document = Crig::Completion::UserContent.document_file_id("file_123")
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(document.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent))
    )
    request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(message)
    )

    payload = Crig::Providers::Mistral::MistralCompletionRequest
      .from_request(Crig::Providers::Mistral::MISTRAL_SMALL, request)
      .to_json_value

    payload["messages"][0]["content"].should eq(JSON.parse(%([{
      "type":"file","file_id":"file_123"
    }])))
  end

  it "keeps text and image content together in one Mistral user turn" do
    image = Crig::Completion::UserContent.image_base64("aGVsbG8=", Crig::Completion::ImageMediaType::PNG)
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
        Crig::Completion::UserContent.text("describe this").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        image.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
      ])
    )

    converted = Crig::Providers::Mistral::Message.from_core_message(message)
    converted.size.should eq(1)
  end

  it "rejects image and audio parts with no payload" do
    [
      Crig::Completion::UserContent.new(Crig::Completion::UserContent::Kind::Image),
      Crig::Completion::UserContent.new(Crig::Completion::UserContent::Kind::Audio),
    ].each do |content|
      message = Crig::Completion::Message.new(
        Crig::Completion::Message::Role::User,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(content.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent))
      )

      expect_raises(Crig::Completion::MessageError, /Missing Mistral user/) do
        Crig::Providers::Mistral::Message.from_core_message(message)
      end
    end
  end

  it "maps inline document bytes to a Mistral document_url chunk" do
    document = Crig::Completion::UserContent.document_raw("hello".to_slice, Crig::Completion::DocumentMediaType::TXT)
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(document.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent))
    )
    request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(message)
    )

    payload = Crig::Providers::Mistral::MistralCompletionRequest
      .from_request(Crig::Providers::Mistral::MISTRAL_SMALL, request)
      .to_json_value

    payload["messages"][0]["content"].should eq(JSON.parse(%([{
      "type":"document_url","document_url":"data:text/plain;base64,aGVsbG8="
    }])))
  end

  it "rejects a document part with no usable payload" do
    document = Crig::Completion::UserContent.new(Crig::Completion::UserContent::Kind::Document)
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(document.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent))
    )

    expect_raises(Crig::Completion::MessageError, /Missing Mistral user document/) do
      Crig::Providers::Mistral::Message.from_core_message(message)
    end
  end

  it "maps streaming assistant content while skipping reasoning" do
    Crig::Providers::Mistral.assistant_content_to_streaming_choice(
      Crig::Completion::AssistantContent.reasoning("hidden")
    ).should be_nil

    text_choice = Crig::Providers::Mistral.assistant_content_to_streaming_choice(
      Crig::Completion::AssistantContent.text("visible")
    )
    text_choice.should eq(Crig::RawStreamingChoice(Crig::Providers::Mistral::CompletionResponse).message("visible"))

    tool_choice = Crig::Providers::Mistral.assistant_content_to_streaming_choice(
      Crig::Completion::AssistantContent.tool_call("call_2", "add", JSON.parse(%({"x":2,"y":3})))
    )
    tool_choice.should_not be_nil
    tool_choice.not_nil!.kind.tool_call?.should be_true
    tool_choice.not_nil!.tool_call.not_nil!.id.should eq("call_2")
    tool_choice.not_nil!.tool_call.not_nil!.name.should eq("add")
    tool_choice.not_nil!.tool_call.not_nil!.arguments.should eq(JSON.parse(%({"x":2,"y":3})))
  end

  it "streams content followed by Mistral's native terminal response" do
    server = FakeOpenAIChatServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({"id":"cmpl_stream","object":"chat.completion","model":"mistral-small-latest","created":1,
          "usage":{"prompt_tokens":2,"completion_tokens":3,"total_tokens":5},
          "choices":[{"index":0,"message":{"role":"assistant","content":"hello"},"finish_reason":"stop"}]}),
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    model = Crig::Providers::Mistral::Client.new("key", "http://127.0.0.1:#{address.port}")
      .completion_model("mistral-small-latest")
    stream = model.stream(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hi").build)
    items = [] of Crig::StreamedAssistantContent(Crig::Providers::Mistral::CompletionResponse)
    stream.each_item { |item| items << item }

    items.first.text.not_nil!.text.should eq("hello")
    items.last.final.not_nil!.usage.not_nil!.total_tokens.should eq(5)
    http_server.close
  end

  it "preserves Mistral's correlation ID on a failed completion response" do
    http_server = HTTP::Server.new do |context|
      context.response.status_code = 429
      context.response.headers["mistral-correlation-id"] = "req-mistral-429"
      context.response.headers["Retry-After"] = "20"
      context.response.content_type = "application/json"
      context.response.print(%({"message":"slow down"}))
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    model = Crig::Providers::Mistral::Client.new("key", "http://127.0.0.1:#{address.port}")
      .completion_model("mistral-small-latest")
    error = expect_raises(Crig::Completion::CompletionError) do
      model.completion(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hi").build)
    end

    error.kind.provider_response?.should be_true
    error.provider_request_id.should eq("req-mistral-429")
    error.provider_response_headers.not_nil!["Retry-After"].should eq("20")
    http_server.close
  end

  it "errors when all request messages are filtered out" do
    request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(
        Crig::Completion::Message.new(
          Crig::Completion::Message::Role::Assistant,
          Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
            Crig::Completion::AssistantContent.reasoning("hidden").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
          ),
        )
      ),
    )

    expect_raises(Crig::Completion::CompletionError, "Mistral request has no provider-compatible messages after conversion") do
      Crig::Providers::Mistral::MistralCompletionRequest.from_request(Crig::Providers::Mistral::MISTRAL_SMALL, request)
    end
  end

  it "deserializes mistral transcription responses" do
    response = Crig::Providers::Mistral::MistralTranscriptionResponse.from_json(%(
      {"model":"voxtral-mini-latest","text":"The sun was setting slowly, casting long shadows across the empty field.","language":null,"segments":[{"text":"The sun was setting slowly, casting long shadows across the empty field.","start":0.2,"end":4.6,"speaker_id":"speaker_1","type":"transcription_segment"}],"usage":{"prompt_audio_seconds":5,"prompt_tokens":5,"total_tokens":404,"completion_tokens":24,"prompt_tokens_details":{"cached_tokens":368}},"finish_reason":null}
    ))

    response.language.should be_nil
    response.model.should eq(Crig::Providers::Mistral::VOXTRAL_MINI)
    response.segments.size.should eq(1)
    response.segments[0].start.should eq(0.2_f32)
    response.segments[0].end.should eq(4.6_f32)
    response.segments[0].speaker_id.should eq("speaker_1")
    response.segments[0].segment_type.should eq("transcription_segment")
    response.usage.prompt_audio_seconds.should eq(5)
    response.usage.prompt_tokens.should eq(5)
    response.usage.total_tokens.should eq(404)
    response.usage.prompt_tokens_details.not_nil!["cached_tokens"].as_i.should eq(368)
  end

  it "converts mistral transcription responses into core responses" do
    mistral_response = Crig::Providers::Mistral::MistralTranscriptionResponse.new(
      model: Crig::Providers::Mistral::VOXTRAL_MINI,
      segments: [
        Crig::Providers::Mistral::SegmentChunk.new(
          0.0_f32,
          1.0_f32,
          "Lorem Ipsum is simply dummy text of the printing and typesetting industry.",
          segment_type: "speech",
        ),
      ],
      text: "Lorem Ipsum is simply dummy text of the printing and typesetting industry.",
      usage: Crig::Providers::Mistral::TranscriptionUsage.new(
        prompt_audio_seconds: 1,
        prompt_tokens: 10,
        total_tokens: 20,
        completion_tokens: 10,
      ),
      language: "en",
    )

    response = mistral_response.to_crig_response

    response.text.should eq("Lorem Ipsum is simply dummy text of the printing and typesetting industry.")
    response.response.model.should eq(Crig::Providers::Mistral::VOXTRAL_MINI)
    response.response.language.should eq("en")
  end
end
