require "../../spec_helper"
describe Crig::Providers::OpenRouter::Client do
  it "supports rust-shaped client initialization" do
    client = Crig::Providers::OpenRouter::Client.new("dummy-key")
    builder_client = Crig::Providers::OpenRouter::Client.builder
      .api_key("dummy-key")
      .build

    client.api_key.token.should eq("dummy-key")
    builder_client.api_key.token.should eq("dummy-key")
  end

  it "retains app identity and at most two marketplace categories" do
    client = Crig::Providers::OpenRouter::Client.builder
      .api_key("dummy-key")
      .with_app_identity("My App", "https://myapp.example.com")
      .with_app_categories(["cli-agent", "ide-extension", "chat"])
      .build

    client.app_title.should eq("My App")
    client.app_url.should eq("https://myapp.example.com")
    client.app_categories.should eq(["cli-agent", "ide-extension"])

    plain = Crig::Providers::OpenRouter::Client.builder.api_key("dummy-key").with_app_categories([] of String).build
    plain.app_title.should be_nil
    plain.app_url.should be_nil
    plain.app_categories.should eq([] of String)
  end
end

describe Crig::Providers::OpenRouter::Usage do
  it "preserves completion reasoning details and the output-token fallback" do
    usage = Crig::Providers::OpenRouter::Usage.from_json(%({
      "prompt_tokens":10,
      "total_tokens":30,
      "completion_tokens_details":{"audio_tokens":0,"reasoning_tokens":12}
    }))

    normalized = usage.token_usage.not_nil!
    normalized.output_tokens.should eq(20)
    normalized.reasoning_tokens.should eq(12)

    [nil, JSON.parse("null")].each do |details|
      body = {"prompt_tokens" => 5, "completion_tokens" => 3, "total_tokens" => 8}.to_json
      body = JSON.parse(body).as_h
      body["completion_tokens_details"] = details if details
      Crig::Providers::OpenRouter::Usage.from_json(body.to_json).token_usage.not_nil!.reasoning_tokens.should be_nil
    end
    zeroed = {"prompt_tokens" => 5, "completion_tokens" => 3, "total_tokens" => 8}.to_json
    zeroed = JSON.parse(zeroed).as_h
    zeroed["completion_tokens_details"] = JSON.parse(%({"reasoning_tokens":0}))
    Crig::Providers::OpenRouter::Usage.from_json(zeroed.to_json).token_usage.not_nil!.reasoning_tokens.should eq(0)
    Crig::Providers::OpenRouter::Usage.from_json(%({"prompt_tokens":1,"completion_tokens":1,"total_tokens":2})).to_json.should_not contain("completion_tokens_details")
  end
end

describe Crig::Providers::OpenRouter::UserContent do
  it "serializes and deserializes text, file, audio, and video payloads" do
    text = Crig::Providers::OpenRouter::UserContent.text("Hello, world!").to_json_value
    text["type"].as_s.should eq("text")
    text["text"].as_s.should eq("Hello, world!")

    file = Crig::Providers::OpenRouter::UserContent.file_base64("JVBERi0xLjQ=", "application/pdf", "report.pdf").to_json_value
    file["type"].as_s.should eq("file")
    file["file"]["file_data"].as_s.should eq("data:application/pdf;base64,JVBERi0xLjQ=")
    file["file"]["filename"].as_s.should eq("report.pdf")

    audio = Crig::Providers::OpenRouter::UserContent.audio_base64("SGVsbG8=", Crig::Completion::AudioMediaType::WAV).to_json_value
    audio["type"].as_s.should eq("input_audio")
    audio["input_audio"]["format"].as_s.should eq("wav")

    video = Crig::Providers::OpenRouter::UserContent.video_base64("SGVsbG8=", Crig::Completion::VideoMediaType::MP4).to_json_value
    video["type"].as_s.should eq("video_url")
    video["video_url"]["url"].as_s.should eq("data:video/mp4;base64,SGVsbG8=")

    parsed = Crig::Providers::OpenRouter::UserContent.from_json_value(JSON.parse(%({
      "type":"image_url",
      "image_url":{"url":"https://example.com/image.png","detail":"high"}
    })))

    parsed.kind.image_url?.should be_true
    parsed.image_url.not_nil!.url.should eq("https://example.com/image.png")
    parsed.image_url.not_nil!.detail.should eq(Crig::Completion::ImageDetail::High)
  end

  it "converts core rig content and preserves provider-specific errors" do
    image = Crig::Completion::UserContent.image_base64("SGVsbG8=", Crig::Completion::ImageMediaType::JPEG, Crig::Completion::ImageDetail::Low)
    converted = Crig::Providers::OpenRouter::UserContent.from_core(image)
    converted.kind.image_url?.should be_true
    converted.image_url.not_nil!.url.should eq("data:image/jpeg;base64,SGVsbG8=")
    converted.image_url.not_nil!.detail.should eq(Crig::Completion::ImageDetail::Low)

    audio = Crig::Completion::UserContent.audio_url("https://example.com/audio.wav", Crig::Completion::AudioMediaType::WAV)
    expect_raises(Crig::EncodeError, /base64/) do
      Crig::Providers::OpenRouter::UserContent.from_core(audio)
    end
  end

  it "matches the rust file and conversion coverage" do
    image_url = Crig::Providers::OpenRouter::UserContent.image_url("https://example.com/image.png").to_json_value
    image_url["type"].as_s.should eq("image_url")
    image_url["image_url"]["url"].as_s.should eq("https://example.com/image.png")
    image_url["image_url"]["detail"]?.should be_nil

    image_detail = Crig::Providers::OpenRouter::UserContent
      .image_url_with_detail("https://example.com/image.png", Crig::Completion::ImageDetail::High)
      .to_json_value
    image_detail["image_url"]["detail"].as_s.should eq("high")

    image_base64 = Crig::Providers::OpenRouter::UserContent
      .image_base64("SGVsbG8=", "image/png", Crig::Completion::ImageDetail::Low)
      .to_json_value
    image_base64["image_url"]["url"].as_s.should eq("data:image/png;base64,SGVsbG8=")
    image_base64["image_url"]["detail"].as_s.should eq("low")

    file_url = Crig::Providers::OpenRouter::UserContent
      .file_url("https://example.com/doc.pdf", "document.pdf")
      .to_json_value
    file_url["file"]["file_data"].as_s.should eq("https://example.com/doc.pdf")
    file_url["file"]["filename"].as_s.should eq("document.pdf")

    parsed_text = Crig::Providers::OpenRouter::UserContent.from_json_value(JSON.parse(%({"type":"text","text":"Hello!"})))
    parsed_text.kind.text?.should be_true
    parsed_text.text.should eq("Hello!")

    parsed_file = Crig::Providers::OpenRouter::UserContent.from_json_value(JSON.parse(%({
      "type":"file",
      "file":{"filename":"doc.pdf","file_data":"https://example.com/doc.pdf"}
    })))
    parsed_file.kind.file?.should be_true
    parsed_file.file.not_nil!.filename.should eq("doc.pdf")
    parsed_file.file.not_nil!.file_data.should eq("https://example.com/doc.pdf")

    parsed_video = Crig::Providers::OpenRouter::UserContent.from_json_value(JSON.parse(%({
      "type":"video_url",
      "video_url":{"url":"https://example.com/video.mp4"}
    })))
    parsed_video.kind.video_url?.should be_true
    parsed_video.video_url.not_nil!.url.should eq("https://example.com/video.mp4")

    from_text = Crig::Providers::OpenRouter::UserContent.from_string("Hello")
    from_text.kind.text?.should be_true
    from_text.text.should eq("Hello")

    Crig::Providers::OpenRouter::UserContent
      .from_core(Crig::Completion::UserContent.text("Hello"))
      .text.should eq("Hello")

    image = Crig::Providers::OpenRouter::UserContent.from_core(
      Crig::Completion::UserContent.image_url("https://example.com/img.png", Crig::Completion::ImageMediaType::PNG, Crig::Completion::ImageDetail::High)
    )
    image.kind.image_url?.should be_true
    image.image_url.not_nil!.url.should eq("https://example.com/img.png")
    image.image_url.not_nil!.detail.should eq(Crig::Completion::ImageDetail::High)

    image_b64 = Crig::Providers::OpenRouter::UserContent.from_core(
      Crig::Completion::UserContent.image_base64("SGVsbG8=", Crig::Completion::ImageMediaType::JPEG, Crig::Completion::ImageDetail::Low)
    )
    image_b64.image_url.not_nil!.url.should eq("data:image/jpeg;base64,SGVsbG8=")
    image_b64.image_url.not_nil!.detail.should eq(Crig::Completion::ImageDetail::Low)

    document_url = Crig::Providers::OpenRouter::UserContent.from_core(
      Crig::Completion::UserContent.document_url("https://example.com/doc.pdf", Crig::Completion::DocumentMediaType::PDF)
    )
    document_url.kind.file?.should be_true
    document_url.file.not_nil!.file_data.should eq("https://example.com/doc.pdf")
    document_url.file.not_nil!.filename.should eq("document.pdf")

    document_b64 = Crig::Providers::OpenRouter::UserContent.from_core(
      Crig::Completion::UserContent.new(
        Crig::Completion::UserContent::Kind::Document,
        document: Crig::Completion::Document.new(
          Crig::Completion::DocumentSourceKind.base64("JVBERi0xLjQ="),
          Crig::Completion::DocumentMediaType::PDF,
        ),
      )
    )
    document_b64.file.not_nil!.file_data.should eq("data:application/pdf;base64,JVBERi0xLjQ=")
    document_b64.file.not_nil!.filename.should eq("document.pdf")

    document_text = Crig::Providers::OpenRouter::UserContent.from_core(
      Crig::Completion::UserContent.document_text("Plain text document content", Crig::Completion::DocumentMediaType::TXT)
    )
    document_text.kind.text?.should be_true
    document_text.text.should eq("Plain text document content")

    video_url = Crig::Providers::OpenRouter::UserContent.from_core(
      Crig::Completion::UserContent.new(
        Crig::Completion::UserContent::Kind::Video,
        video: Crig::Completion::Video.new(
          Crig::Completion::DocumentSourceKind.url("https://example.com/video.mp4"),
          Crig::Completion::VideoMediaType::MP4,
        ),
      )
    )
    video_url.kind.video_url?.should be_true
    video_url.video_url.not_nil!.url.should eq("https://example.com/video.mp4")

    video_b64 = Crig::Providers::OpenRouter::UserContent.from_core(
      Crig::Completion::UserContent.new(
        Crig::Completion::UserContent::Kind::Video,
        video: Crig::Completion::Video.new(
          Crig::Completion::DocumentSourceKind.base64("SGVsbG8="),
          Crig::Completion::VideoMediaType::MP4,
        ),
      )
    )
    video_b64.video_url.not_nil!.url.should eq("data:video/mp4;base64,SGVsbG8=")

    audio_b64 = Crig::Providers::OpenRouter::UserContent.from_core(
      Crig::Completion::UserContent.audio_base64("audiodata", Crig::Completion::AudioMediaType::MP3)
    )
    audio_b64.kind.input_audio?.should be_true
    audio_b64.input_audio.not_nil!.data.should eq("audiodata")
    audio_b64.input_audio.not_nil!.format.should eq("mp3")

    video_url_without_type = Crig::Providers::OpenRouter::UserContent.from_core(
      Crig::Completion::UserContent.new(
        Crig::Completion::UserContent::Kind::Video,
        video: Crig::Completion::Video.new(
          Crig::Completion::DocumentSourceKind.url("https://example.com/video.mp4"),
          nil,
        ),
      )
    )
    video_url_without_type.kind.video_url?.should be_true
    video_url_without_type.video_url.not_nil!.url.should eq("https://example.com/video.mp4")

    openai_text = Crig::Providers::OpenRouter::UserContent.from_openai(
      Crig::Providers::OpenAI::Chat::UserContent.text("Hello")
    )
    openai_text.kind.text?.should be_true
    openai_text.text.should eq("Hello")

    openai_image = Crig::Providers::OpenRouter::UserContent.from_openai(
      Crig::Providers::OpenAI::Chat::UserContent.image("https://example.com/img.png", "auto")
    )
    openai_image.kind.image_url?.should be_true
    openai_image.image_url.not_nil!.url.should eq("https://example.com/img.png")
    openai_image.image_url.not_nil!.detail.should eq(Crig::Completion::ImageDetail::Auto)

    openai_audio = Crig::Providers::OpenRouter::UserContent.from_openai(
      Crig::Providers::OpenAI::Chat::UserContent.audio("audiodata", "flac")
    )
    openai_audio.kind.input_audio?.should be_true
    openai_audio.input_audio.not_nil!.data.should eq("audiodata")
    openai_audio.input_audio.not_nil!.format.should eq("flac")

    expect_raises(Crig::EncodeError, /media type required/) do
      Crig::Providers::OpenRouter::UserContent.from_core(
        Crig::Completion::UserContent.new(
          Crig::Completion::UserContent::Kind::Image,
          image: Crig::Completion::Image.new(
            Crig::Completion::DocumentSourceKind.base64("SGVsbG8="),
            nil,
            nil,
          ),
        )
      )
    end

    expect_raises(Crig::EncodeError, /base64/) do
      Crig::Providers::OpenRouter::UserContent.from_core(
        Crig::Completion::UserContent.new(
          Crig::Completion::UserContent::Kind::Image,
          image: Crig::Completion::Image.new(
            Crig::Completion::DocumentSourceKind.raw(Bytes[1, 2, 3]),
            Crig::Completion::ImageMediaType::PNG,
            nil,
          ),
        )
      )
    end

    expect_raises(Crig::EncodeError, /media type/) do
      Crig::Providers::OpenRouter::UserContent.from_core(
        Crig::Completion::UserContent.new(
          Crig::Completion::UserContent::Kind::Video,
          video: Crig::Completion::Video.new(
            Crig::Completion::DocumentSourceKind.base64("SGVsbG8="),
            nil,
          ),
        )
      )
    end

    expect_raises(Crig::EncodeError, /base64/) do
      Crig::Providers::OpenRouter::UserContent.from_core(
        Crig::Completion::UserContent.new(
          Crig::Completion::UserContent::Kind::Video,
          video: Crig::Completion::Video.new(
            Crig::Completion::DocumentSourceKind.raw(Bytes[1, 2, 3]),
            Crig::Completion::VideoMediaType::MP4,
          ),
        )
      )
    end

    expect_raises(Crig::EncodeError, /media type required/) do
      Crig::Providers::OpenRouter::UserContent.from_core(
        Crig::Completion::UserContent.new(
          Crig::Completion::UserContent::Kind::Audio,
          audio: Crig::Completion::Audio.new(
            Crig::Completion::DocumentSourceKind.base64("audiodata"),
            nil,
          ),
        )
      )
    end

    expect_raises(Crig::EncodeError, /base64/) do
      Crig::Providers::OpenRouter::UserContent.from_core(
        Crig::Completion::UserContent.new(
          Crig::Completion::UserContent::Kind::Audio,
          audio: Crig::Completion::Audio.new(
            Crig::Completion::DocumentSourceKind.raw(Bytes[1, 2, 3]),
            Crig::Completion::AudioMediaType::MP3,
          ),
        )
      )
    end
  end
end

describe Crig::Providers::OpenRouter::Message do
  it "serializes single-text user content as a plain string and mixed content as an array" do
    single = Crig::Providers::OpenRouter::Message.user(
      Crig::OneOrMany(Crig::Providers::OpenRouter::UserContent).one(
        Crig::Providers::OpenRouter::UserContent.text("Hello")
      )
    ).to_json_value
    single["role"].as_s.should eq("user")
    single["content"].as_s.should eq("Hello")

    mixed = Crig::Providers::OpenRouter::Message.user(
      Crig::OneOrMany(Crig::Providers::OpenRouter::UserContent).many([
        Crig::Providers::OpenRouter::UserContent.text("Check this image:"),
        Crig::Providers::OpenRouter::UserContent.image_url("https://example.com/img.png"),
      ])
    ).to_json_value
    mixed["content"].as_a.size.should eq(2)
    mixed["content"].as_a.first["type"].as_s.should eq("text")
    mixed["content"].as_a.last["type"].as_s.should eq("image_url")
  end

  it "emits reasoning details from assistant reasoning content" do
    reasoning = Crig::Completion::Reasoning.new([
      Crig::Completion::ReasoningContent.text("step", "sig_step"),
      Crig::Completion::ReasoningContent.summary("summary"),
      Crig::Completion::ReasoningContent.encrypted("enc_blob"),
    ], "rs_2")

    messages = Crig::Providers::OpenRouter::Message.from_core_message(
      Crig::Completion::Message.new(
        Crig::Completion::Message::Role::Assistant,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
          Crig::Completion::AssistantContent.new(
            Crig::Completion::AssistantContent::Kind::Reasoning,
            reasoning: reasoning,
          )
        ),
      )
    )

    assistant = messages.first
    assistant.kind.assistant?.should be_true
    assistant.reasoning.should be_nil
    assistant.reasoning_details.size.should eq(3)
    assistant.reasoning_details.first.kind.text?.should be_true
    assistant.reasoning_details.first.id.should eq("rs_2")
  end

  it "matches the rust message conversion coverage for files and assistant defaults" do
    file_message = Crig::Providers::OpenRouter::Message.user(
      Crig::OneOrMany(Crig::Providers::OpenRouter::UserContent).many([
        Crig::Providers::OpenRouter::UserContent.text("Analyze this PDF:"),
        Crig::Providers::OpenRouter::UserContent.file_url("https://example.com/doc.pdf", "document.pdf"),
      ])
    ).to_json_value
    file_message["role"].as_s.should eq("user")
    file_message["content"].as_a.size.should eq(2)
    file_message["content"][1]["type"].as_s.should eq("file")
    file_message["content"][1]["file"]["file_data"].as_s.should eq("https://example.com/doc.pdf")

    assistant = Crig::Providers::OpenRouter::Message.from_json_value(JSON.parse(%({
      "role":"assistant",
      "content":"Hello world",
      "refusal":null,
      "reasoning":null
    })))
    assistant.kind.assistant?.should be_true
    assistant.assistant_content.size.should eq(1)
    assistant.reasoning_details.should eq([] of Crig::Providers::OpenRouter::ReasoningDetails)

    pdf_message = Crig::Providers::OpenRouter::Message.from_core_message(
      Crig::Completion::Message.new(
        Crig::Completion::Message::Role::User,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
          Crig::Completion::UserContent.text("Analyze this PDF:"),
          Crig::Completion::UserContent.document_url("https://example.com/doc.pdf", Crig::Completion::DocumentMediaType::PDF),
        ] of (Crig::Completion::UserContent | Crig::Completion::AssistantContent)),
      )
    ).first
    pdf_json = pdf_message.to_json_value
    pdf_json["content"].as_a[1]["type"].as_s.should eq("file")
    pdf_json["content"].as_a[1]["file"]["file_data"].as_s.should eq("https://example.com/doc.pdf")

    openai_user = Crig::Providers::OpenAI::Chat::Message.user(
      Crig::OneOrMany(Crig::Providers::OpenAI::Chat::UserContent).many([
        Crig::Providers::OpenAI::Chat::UserContent.text("Hello"),
        Crig::Providers::OpenAI::Chat::UserContent.image("https://example.com/img.png"),
      ])
    )
    converted_user = Crig::Providers::OpenRouter::Message.from_openai(openai_user)
    converted_user.kind.user?.should be_true
    converted_user.user_content.not_nil!.size.should eq(2)
  end
end

describe Crig::Providers::OpenRouter::CompletionModel do
  it "includes normalized direct documents in request messages" do
    request = Crig::Completion::Request::CompletionRequest.new(
      [Crig::Completion::Message.user("What is glarb-glarb?")],
      documents: [Crig::Completion::Request::Document.new("doc_1", "Definition of glarb-glarb: an ancient tool.")],
    )

    payload = Crig::Providers::OpenRouter::CompletionModel
      .build_request("openai/gpt-4o-mini", request, false)
      .to_json_value

    payload["messages"].to_json.should contain("glarb-glarb")
  end

  it "serializes caller max tokens in completion requests" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
      .max_tokens(512_i64)
      .build

    payload = Crig::Providers::OpenRouter::CompletionModel
      .build_request("openai/gpt-4o-mini", request, false)
      .to_json_value

    payload["max_tokens"].as_i.should eq(512)
  end

  it "uses the request model override when present and the default model when absent" do
    override_request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: Crig::OneOrMany(Crig::Completion::Message).one(Crig::Completion::Message.user("Hello")),
      model: "google/gemini-2.5-flash",
    )
    default_request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: Crig::OneOrMany(Crig::Completion::Message).one(Crig::Completion::Message.user("Hello")),
    )

    override_payload = Crig::Providers::OpenRouter::CompletionModel.build_request("openai/gpt-4o-mini", override_request, false).to_json_value
    default_payload = Crig::Providers::OpenRouter::CompletionModel.build_request("openai/gpt-4o-mini", default_request, false).to_json_value

    override_payload["model"].as_s.should eq("google/gemini-2.5-flash")
    default_payload["model"].as_s.should eq("openai/gpt-4o-mini")
  end

  it "serializes named tool-choice functions using the openrouter wire shape" do
    request = Crig::Completion::Request::CompletionRequestBuilder
      .from_prompt("Hello")
      .tool_choice(Crig::Completion::ToolChoice.specific(["lookup_weather", "lookup_time"]))
      .build

    payload = Crig::Providers::OpenRouter::CompletionModel
      .build_request("openai/gpt-4o-mini", request, false)
      .to_json_value

    tool_choice = payload["tool_choice"].as_a
    tool_choice.size.should eq(2)
    tool_choice[0]["type"].as_s.should eq("function")
    tool_choice[0]["function"]["name"].as_s.should eq("lookup_weather")
    tool_choice[1]["function"]["name"].as_s.should eq("lookup_time")
  end

  it "posts chat completions requests and returns converted assistant content" do
    server = FakeOpenRouterChatServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({
          "id":"resp_123",
          "object":"chat.completion",
          "created":1,
          "model":"openrouter/test-model",
          "choices":[{
            "index":0,
            "finish_reason":"stop",
            "message":{"role":"assistant","content":"hello","reasoning":null}
          }],
          "usage":{"prompt_tokens":2,"completion_tokens":1,"total_tokens":3}
        }),
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::OpenRouter::Client.new("test-key", "http://127.0.0.1:#{address.port}/api/v1")
    model = client.completion_model(Crig::Providers::OpenRouter::CLAUDE_3_7_SONNET)
    response = model.completion(
      model.completion_request("Hello").build
    )

    response.choice.first.text.not_nil!.text.should eq("hello")
    response.usage.total_tokens.should eq(3)
    server.requests.first["model"].as_s.should eq(Crig::Providers::OpenRouter::CLAUDE_3_7_SONNET)

    http_server.close
  end

  it "parses streaming text, reasoning, and tool call deltas" do
    server = FakeOpenRouterChatServer.new do |_request|
      {
        content_type: "text/event-stream",
        body:         <<-SSE,
data: {"id":"gen-1","model":"openrouter/test-model","choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"id":"call_123","type":"function","function":{"name":"search","arguments":""}}]}}]}

data: {"id":"gen-2","model":"openrouter/test-model","choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"function":{"arguments":"{\\"query\\":"}}],"reasoning":"step"}}],"usage":{"prompt_tokens":3,"completion_tokens":2,"total_tokens":5}}

data: {"id":"gen-3","model":"openrouter/test-model","choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"function":{"arguments":"\\"Rust\\"}"}}],"content":"done"},"finish_reason":"tool_calls"}]}

data: [DONE]

SSE
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::OpenRouter::Client.new("test-key", "http://127.0.0.1:#{address.port}/api/v1")
    response = client.completion_model(Crig::Providers::OpenRouter::QWEN_QWQ_32B).stream(
      Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Search").build
    )

    items = [] of Crig::StreamedAssistantContent(Crig::Providers::OpenRouter::StreamingCompletionResponse)
    response.each_item { |item| items << item }

    items.any? { |item| item.kind.reasoning_delta? && item.reasoning_delta == "step" }.should be_true
    items.any? { |item| item.kind.text? && item.text.not_nil!.text == "done" }.should be_true
    items.any? { |item| item.kind.tool_call? && item.tool_call.not_nil!.function.name == "search" }.should be_true
    items.last.kind.final?.should be_true
    response.message_id.should eq("gen-1")

    http_server.close
  end
end

describe Crig::Providers::OpenRouter::EmbeddingModel do
  it "posts embeddings requests with dimensions, encoding format, and user" do
    server = FakeOpenRouterEmbeddingServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({
          "object":"list",
          "data":[{"object":"embedding","embedding":[0.1,0.2],"index":0}],
          "model":"openrouter/embed",
          "usage":{"prompt_tokens":2,"completion_tokens":0,"total_tokens":2}
        }),
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::OpenRouter::Client.new("test-key", "http://127.0.0.1:#{address.port}/api/v1")
    model = Crig::Providers::OpenRouter::EmbeddingModel
      .with_encoding_format(client, "openrouter/embed", 2, Crig::Providers::OpenRouter::EncodingFormat::Float)
      .user("user-1")

    embeddings = model.embed_texts(["hello"])

    embeddings.first.document.should eq("hello")
    embeddings.first.vec.should eq([0.1, 0.2])
    posted = server.requests.first
    posted["model"].as_s.should eq("openrouter/embed")
    posted["dimensions"].as_i.should eq(2)
    posted["encoding_format"].as_s.should eq("float")
    posted["user"].as_s.should eq("user-1")

    http_server.close
  end

  it "surfaces provider-reported usage from embed_texts_with_usage" do
    server = FakeOpenRouterEmbeddingServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({
          "object":"list",
          "data":[{"object":"embedding","embedding":[0.1],"index":0}],
          "model":"openrouter/embed",
          "usage":{"prompt_tokens":2,"completion_tokens":0,"total_tokens":2}
        }),
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::OpenRouter::Client.new("test-key", "http://127.0.0.1:#{address.port}/api/v1")
    model = Crig::Providers::OpenRouter::EmbeddingModel.new(client, "openrouter/embed", 0)

    response = model.embed_texts_with_usage(["hello"])

    response.embeddings.size.should eq(1)
    response.usage.total_tokens.should eq(2)
    response.usage.input_tokens.should eq(2)

    http_server.close
  end

  it "returns unreported usage when the provider omits it" do
    server = FakeOpenRouterEmbeddingServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({
          "object":"list",
          "data":[{"object":"embedding","embedding":[0.1],"index":0}],
          "model":"openrouter/embed"
        }),
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::OpenRouter::Client.new("test-key", "http://127.0.0.1:#{address.port}/api/v1")
    model = Crig::Providers::OpenRouter::EmbeddingModel.new(client, "openrouter/embed", 0)

    response = model.embed_texts_with_usage(["hello"])

    response.usage.is_reported?.should be_false

    http_server.close
  end
end

describe Crig::Providers::OpenRouter::StreamingCompletionChunk do
  it "deserializes streaming chunks, tool call deltas, and usage" do
    chunk = Crig::Providers::OpenRouter::StreamingCompletionChunk.from_json_value(JSON.parse(%({
      "id":"gen-abc123",
      "choices":[{
        "index":0,
        "delta":{
          "role":"assistant",
          "tool_calls":[{"index":0,"id":"call_abc","type":"function","function":{"name":"get_weather","arguments":"{\\"location\\":"}}]
        }
      }],
      "model":"gpt-4",
      "usage":{"prompt_tokens":100,"completion_tokens":50,"total_tokens":150}
    })))

    chunk.id.should eq("gen-abc123")
    chunk.choices.first.delta.tool_calls.first.id.should eq("call_abc")
    chunk.usage.not_nil!.total_tokens.should eq(150)
    Crig::Providers::OpenRouter::FinishReason.from_string("tool_calls").tool_calls?.should be_true
  end

  it "matches the rust multiple tool-call delta and error parsing coverage" do
    start_chunk = Crig::Providers::OpenRouter::StreamingCompletionChunk.from_json_value(JSON.parse(%({
      "id":"gen-1",
      "choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"id":"call_123","type":"function","function":{"name":"search","arguments":""}}]}}],
      "created":1234567890,
      "model":"gpt-4",
      "object":"chat.completion.chunk"
    })))
    delta1 = Crig::Providers::OpenRouter::StreamingCompletionChunk.from_json_value(JSON.parse(%({
      "id":"gen-2",
      "choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"function":{"arguments":"{\\"query\\":"}}]}}],
      "created":1234567890,
      "model":"gpt-4",
      "object":"chat.completion.chunk"
    })))
    delta2 = Crig::Providers::OpenRouter::StreamingCompletionChunk.from_json_value(JSON.parse(%({
      "id":"gen-3",
      "choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"function":{"arguments":"\\"Rust programming\\"}"}}]}}],
      "created":1234567890,
      "model":"gpt-4",
      "object":"chat.completion.chunk"
    })))

    start_chunk.choices.first.delta.tool_calls.first.id.should eq("call_123")
    delta1.choices.first.delta.tool_calls.first.function.arguments.should eq(%({"query":))
    delta2.choices.first.delta.tool_calls.first.function.arguments.should eq(%("Rust programming"}))

    error_chunk = Crig::Providers::OpenRouter::StreamingCompletionChunk.from_json_value(JSON.parse(%({
      "id":"cmpl-abc123",
      "object":"chat.completion.chunk",
      "created":1234567890,
      "model":"gpt-3.5-turbo",
      "provider":"openai",
      "error":{"code":500,"message":"Provider disconnected"},
      "choices":[{"index":0,"delta":{"content":""},"finish_reason":"error"}]
    })))
    error_chunk.error.not_nil!.code.should eq(500)
    error_chunk.error.not_nil!.message.should eq("Provider disconnected")
  end
end
