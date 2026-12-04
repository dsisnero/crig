require "../../../support/gemini_native"
require "../../../spec_helper"
describe Crig::Providers::Gemini::Client do
  it "ports the gemini client initialization" do
    client = Crig::Providers::Gemini::Client.new("dummy-key")
    builder_client = Crig::Providers::Gemini::Client.builder.api_key("dummy-key").build

    client.ext.api_key.should eq("dummy-key")
    builder_client.ext.api_key.should eq("dummy-key")
    client.build_uri("/v1beta/models").should eq("https://generativelanguage.googleapis.com/v1beta/models?key=dummy-key")
    client.build_uri("/v1beta/models", sse: true).should eq("https://generativelanguage.googleapis.com/v1beta/models?key=dummy-key&alt=sse")
  end

  it "builds both families' URIs from one client's credential and root" do
    client = Crig::Providers::Gemini::Client.new("dummy-key")
    config = client.config

    # The Interactions family authenticates by header, so its URI carries no
    # credential; GenerateContent's carries the query.
    config.interactions_uri("/v1beta/interactions").should eq("https://generativelanguage.googleapis.com/v1beta/interactions")
    config.interactions_uri("/v1beta/interactions?foo=bar").should eq("https://generativelanguage.googleapis.com/v1beta/interactions?foo=bar")
    config.uri("/v1beta/models").should contain("key=dummy-key")
  end
end

describe Crig::Providers::Gemini do
  it "ports the gemini completion constants and endpoint helpers" do
    Crig::Providers::Gemini::GEMINI_2_5_FLASH.should eq("gemini-2.5-flash")
    Crig::Providers::Gemini.completion_endpoint("gemini-2.5-flash").should eq("/v1beta/models/gemini-2.5-flash:generateContent")
    Crig::Providers::Gemini.streaming_endpoint("gemini-2.5-flash").should eq("/v1beta/models/gemini-2.5-flash:streamGenerateContent")
  end

  it "resolves the request model override and default" do
    default_request = Crig::Completion::Request::CompletionRequestBuilder
      .from_prompt("hello")
      .build
    override_request = Crig::Completion::Request::CompletionRequestBuilder
      .from_prompt("hello")
      .model("google/gemini-2.5-flash")
      .build

    Crig::Providers::Gemini.resolve_request_model(Crig::Providers::Gemini::GEMINI_2_0_FLASH, default_request).should eq(Crig::Providers::Gemini::GEMINI_2_0_FLASH)
    Crig::Providers::Gemini.resolve_request_model(Crig::Providers::Gemini::GEMINI_2_0_FLASH, override_request).should eq("google/gemini-2.5-flash")
  end
end

describe "Gemini raw generation configuration" do
  it "preserves the complete broader field set on the native wire" do
    config = JSON.parse(%({
      "stopSequences":["DONE","STOP"],
      "responseMimeType":"application/json",
      "responseSchema":{"type":"object","properties":{"name":{"type":"string"}},"required":["name"]},
      "_responseJsonSchema":{"type":"object","properties":{"age":{"type":"integer"}}},
      "responseJsonSchema":{"type":"object","properties":{"city":{"type":"string"}}},
      "candidateCount":1,
      "maxOutputTokens":64,
      "temperature":0.2,
      "topP":0.9,
      "topK":20,
      "presencePenalty":0.1,
      "frequencyPenalty":0.3,
      "responseLogprobs":true,
      "logprobs":5
    }))
    params = JSON::Any.new({"generationConfig" => config})
    ::GeminiNative.sent(::GeminiNative.request(params: params))["generationConfig"].should eq(config)
  end
end

describe Crig::Providers::Gemini::CompletionModel do
  it "constructs the public native model" do
    client = Crig::Providers::Gemini::Client.new("dummy-key")
    model = Crig::Providers::Gemini::CompletionModel.new(client, Crig::Providers::Gemini::GEMINI_2_0_FLASH)

    model.client.should eq(client)
    model.model.should eq(Crig::Providers::Gemini::GEMINI_2_0_FLASH)
  end
end

describe Crig::Providers::Gemini::Content do
  it "deserializes a user message" do
    content = Crig::Providers::Gemini::Content.from_json(%({
      "parts": [
        {"text": "Hello, world!"},
        {"inlineData": {"mimeType": "image/png", "data": "base64encodeddata"}},
        {"functionCall": {"name": "test_function", "args": {"arg1": "value1"}}},
        {"functionResponse": {"name": "test_function", "response": {"result": "success"}}},
        {"fileData": {"mimeType": "application/pdf", "fileUri": "http://example.com/file.pdf"}},
        {"executableCode": {"code": "print('Hello, world!')", "language": "PYTHON"}},
        {"codeExecutionResult": {"output": "Hello, world!", "outcome": "OUTCOME_OK"}}
      ],
      "role": "user"
    }))

    content.role.should eq(Crig::Providers::Gemini::Role::User)
    content.parts.size.should eq(7)
    content.parts[0].part.kind.text?.should be_true
    content.parts[0].part.text.should eq("Hello, world!")
    content.parts[1].part.kind.inline_data?.should be_true
    content.parts[1].part.inline_data.not_nil!.mime_type.should eq("image/png")
    content.parts[2].part.function_call.not_nil!.name.should eq("test_function")
    content.parts[2].part.function_call.not_nil!.args["arg1"].as_s.should eq("value1")
    content.parts[3].part.function_response.not_nil!.response.not_nil!["result"].as_s.should eq("success")
    content.parts[4].part.file_data.not_nil!.file_uri.should eq("http://example.com/file.pdf")
    content.parts[5].part.executable_code.not_nil!.code.should eq("print('Hello, world!')")
    content.parts[6].part.code_execution_result.not_nil!.output.should eq("Hello, world!")
  end

  it "deserializes a model message" do
    content = Crig::Providers::Gemini::Content.from_json(%({
      "parts": [{"text": "Hello, user!"}],
      "role": "model"
    }))

    content.role.should eq(Crig::Providers::Gemini::Role::Model)
    content.parts.size.should eq(1)
    content.parts.first.part.text.should eq("Hello, user!")
  end

  it "emits the producing native reasoning signature in a Gemini part" do
    item = JSON.parse(%({"text":"structured thought","thought":true,"thoughtSignature":"c2ln"}))
    response = GeminiNativeHistory.decode([GeminiNativeHistory.chunk([item], "STOP")])
    body = GeminiNativeHistory.replayed(response)
    body["contents"][1]["parts"][0].should eq(item)
  end

  it "converts a user message into gemini content" do
    content = ::GeminiNative.content(Crig::Completion::Message.user("Hello, world!"))

    content.role.should eq(Crig::Providers::Gemini::Role::User)
    content.parts.size.should eq(1)
    content.parts.first.part.kind.text?.should be_true
    content.parts.first.part.text.should eq("Hello, world!")
  end

  it "converts an assistant message into gemini content" do
    content = ::GeminiNative.content(Crig::Completion::Message.assistant("Hello, user!"))

    content.role.should eq(Crig::Providers::Gemini::Role::Model)
    content.parts.size.should eq(1)
    content.parts.first.part.kind.text?.should be_true
    content.parts.first.part.text.should eq("Hello, user!")
  end

  it "converts an assistant tool call into a gemini function call part" do
    message = Crig::Completion::Message.from(
      Crig::Completion::ToolCall.from_wire(
        "test_tool",
        Crig::Completion::ToolFunction.new("test_function", JSON.parse(%({"arg1":"value1"}))),
      )
    )

    content = ::GeminiNative.content(message)

    content.role.should eq(Crig::Providers::Gemini::Role::Model)
    content.parts.size.should eq(1)
    function_call = content.parts.first.part.function_call.not_nil!
    function_call.name.should eq("test_function")
    function_call.args["arg1"].as_s.should eq("value1")
  end

  it "converts txt documents into text parts" do
    document = Crig::Completion::UserContent.new(
      Crig::Completion::UserContent::Kind::Document,
      document: Crig::Completion::Document.new(
        Crig::Completion::DocumentSourceKind.string("Note: test.md\nPath: /test.md\nContent: Hello World!"),
        Crig::Completion::DocumentMediaType::TXT,
      ),
    )

    content = ::GeminiNative.content(Crig::Completion::Message.from(document))

    content.parts.first.part.kind.text?.should be_true
    content.parts.first.part.text.not_nil!.includes?("Note: test.md").should be_true
    content.parts.first.part.text.not_nil!.includes?("Hello World!").should be_true
  end

  it "converts markdown documents into text parts" do
    document = Crig::Completion::UserContent.new(
      Crig::Completion::UserContent::Kind::Document,
      document: Crig::Completion::Document.new(
        Crig::Completion::DocumentSourceKind.string("# Heading\n\n* List item"),
        Crig::Completion::DocumentMediaType::MARKDOWN,
      ),
    )

    content = ::GeminiNative.content(Crig::Completion::Message.from(document))

    content.parts.first.part.kind.text?.should be_true
    content.parts.first.part.text.should eq("# Heading\n\n* List item")
  end

  it "converts url-backed markdown documents into file data parts" do
    document = Crig::Completion::UserContent.new(
      Crig::Completion::UserContent::Kind::Document,
      document: Crig::Completion::Document.new(
        Crig::Completion::DocumentSourceKind.url("https://generativelanguage.googleapis.com/v1beta/files/test-markdown"),
        Crig::Completion::DocumentMediaType::MARKDOWN,
      ),
    )

    content = ::GeminiNative.content(Crig::Completion::Message.from(document))

    file_data = content.parts.first.part.file_data.not_nil!
    file_data.file_uri.should eq("https://generativelanguage.googleapis.com/v1beta/files/test-markdown")
    file_data.mime_type.should eq("text/markdown")
  end

  it "converts tool results with image content" do
    content = ::GeminiNative.content(
      Crig::Completion::Message.from(
        Crig::Completion::UserContent.new(
          Crig::Completion::UserContent::Kind::ToolResult,
          tool_result: Crig::Completion::ToolResult.new(
            Crig::Completion::CallId.from_wire("test_tool"),
            "test_tool",
            [
              Crig::Completion::ToolResultContent.text(%({"status":"success"})),
              Crig::Completion::ToolResultContent.image_base64(
                "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==",
                Crig::Completion::ImageMediaType::PNG,
              ),
            ] of Crig::Completion::ToolResultContent
          ),
        )
      )
    )

    function_response = content.parts.first.part.function_response.not_nil!
    function_response.name.should eq("test_tool")
    function_response.response.should_not be_nil
    function_response.response.not_nil!["result"].as_s.should eq(%({"status":"success"}))
    function_response.parts.should_not be_nil
    function_response.parts.not_nil!.size.should eq(1)
    function_response.parts.not_nil!.first.inline_data.not_nil!.mime_type.should eq("image/png")
  end

  it "sends URL-backed tool result images as file data" do
    message = Crig::Completion::Message.from(
      Crig::Completion::UserContent.new(
        Crig::Completion::UserContent::Kind::ToolResult,
        tool_result: Crig::Completion::ToolResult.new(
          Crig::Completion::CallId.from_wire("screenshot_tool"),
          "screenshot_tool",
          [Crig::Completion::ToolResultContent.image_url(
            "https://example.com/image.png",
            Crig::Completion::ImageMediaType::PNG,
          )] of Crig::Completion::ToolResultContent
        ),
      )
    )

    encoded = GeminiNative.wire.encode(Crig::Completion::Request::CompletionRequest.new(chat_history: [message]), Crig::Wire::Mode::Unary)
    body = JSON.parse(String.new(encoded.body.bytes.not_nil!))
    body["contents"][0]["parts"][0]["functionResponse"]["parts"][0]["fileData"].should eq(JSON.parse(%({"mimeType":"image/png","fileUri":"https://example.com/image.png"})))
  end
end

describe Crig::Providers::Gemini::GenerateContentResponse do
  it "preserves thought signatures from response reasoning parts" do
    response = Crig::Providers::Gemini::GenerateContentResponse.new(
      "resp_1",
      [
        Crig::Providers::Gemini::ContentCandidate.new(
          content: Crig::Providers::Gemini::Content.new(
            [
              Crig::Providers::Gemini::Part.new(
                Crig::Providers::Gemini::PartKind.text("thinking text"),
                thought: true,
                thought_signature: "thought_sig_123",
              ),
            ],
            role: Crig::Providers::Gemini::Role::Model,
          ),
          finish_reason: Crig::Providers::Gemini::FinishReason::Stop,
        ),
      ],
    )

    converted = gemini_unary(response.to_json)
    reasoning = converted.choice.first.reasoning.not_nil!
    reasoning.text.should eq("thinking text")
    converted.choice.first.native_item.try(&.["thoughtSignature"]).should eq(JSON::Any.new("thought_sig_123"))
  end

  it "deserializes prompt feedback, safety, citation, and logprob metadata" do
    response = Crig::Providers::Gemini::GenerateContentResponse.from_json(%({
      "responseId":"resp_meta",
      "promptFeedback":{
        "blockReason":"SAFETY",
        "safetyRatings":[
          {"category":"HARM_CATEGORY_HATE_SPEECH","probability":"HIGH"}
        ]
      },
      "candidates":[
        {
          "content":{"parts":[{"text":"hello"}],"role":"model"},
          "finishReason":"STOP",
          "safetyRatings":[
            {"category":"HARM_CATEGORY_DANGEROUS_CONTENT","probability":"LOW"}
          ],
          "citationMetadata":{
            "citationSources":[
              {"uri":"https://example.com","startIndex":0,"endIndex":5,"license":"CC-BY"}
            ]
          },
          "tokenCount":4,
          "avgLogprobs":-0.25,
          "logprobsResult":{
            "topCandidates":[
              {"candidates":[{"token":"hello","tokenId":1,"logProbability":-0.25}]}
            ],
            "chosenCandidates":[
              {"token":"hello","tokenId":1,"logProbability":-0.25}
            ]
          },
          "index":0,
          "finishMessage":"done"
        }
      ],
      "usageMetadata":{"promptTokenCount":1,"candidatesTokenCount":1,"totalTokenCount":2}
    }))

    response.prompt_feedback.not_nil!.block_reason.should eq(Crig::Providers::Gemini::BlockReason::Safety)
    response.prompt_feedback.not_nil!.safety_ratings.not_nil!.first.category.should eq(
      Crig::Providers::Gemini::HarmCategory::HarmCategoryHateSpeech
    )
    candidate = response.candidates.first
    candidate.safety_ratings.not_nil!.first.probability.should eq(Crig::Providers::Gemini::HarmProbability::Low)
    candidate.citation_metadata.not_nil!.citation_sources.first.uri.should eq("https://example.com")
    candidate.logprobs_result.not_nil!.chosen_candidates.first.token.should eq("hello")
    candidate.finish_message.should eq("done")
  end
end

describe Crig::Providers::Gemini::ExecutableCode do
  it "serializes execution language using the upstream wire values" do
    payload = JSON.parse(
      Crig::Providers::Gemini::ExecutableCode.new(
        Crig::Providers::Gemini::ExecutionLanguage::Python,
        "print('hi')"
      ).to_json
    )

    payload["language"].as_s.should eq("PYTHON")
    payload["code"].as_s.should eq("print('hi')")
  end
end

describe Crig::Providers::Gemini::CodeExecutionResult do
  it "deserializes code execution outcomes using the upstream wire values" do
    result = Crig::Providers::Gemini::CodeExecutionResult.from_json(%({
      "outcome":"OUTCOME_DEADLINE_EXCEEDED",
      "output":"partial output"
    }))

    result.outcome.should eq(Crig::Providers::Gemini::CodeExecutionOutcome::DeadlineExceeded)
    result.output.should eq("partial output")
  end
end

describe "Crig::Providers::Gemini transcription" do
  it "posts generateContent transcription requests and extracts the returned text" do
    server = FakeGeminiGenerateContentServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({"responseId":"resp","candidates":[{"content":{"parts":[{"text":"hello world"}],"role":"model"}}]}),
        status_code:  nil,
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Gemini::Client.new("gemini-key", "http://127.0.0.1:#{address.port}")
    response = client.transcription("gemini-2.0-flash")
      .call(
        Crig::TranscriptionRequest.new(
          "abc".to_slice,
          "speech.wav",
          temperature: 0.2,
          additional_params: JSON.parse(%({"maxOutputTokens":64}))
        )
      )

    response.text.should eq("hello world")
    request = server.requests.first
    request["generationConfig"]["temperature"].as_f.should eq(0.2)
    request["generationConfig"]["maxOutputTokens"].as_i.should eq(64)
    request["systemInstruction"]["parts"][0]["text"].as_s.should eq(
      "Translate the provided audio exactly. Do not add additional information."
    )
    blob = request["contents"][0]["parts"][0]["inlineData"]
    blob["mimeType"].as_s.should eq("audio/wav")
    Base64.decode_string(blob["data"].as_s).should eq("abc")

    http_server.close
  end

  it "surfaces provider errors from generateContent" do
    server = FakeGeminiGenerateContentServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({"error":"bad transcription"}),
        status_code:  400,
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Gemini::Client.new("gemini-key", "http://127.0.0.1:#{address.port}")

    error = expect_raises(Crig::ProviderError) do
      client.transcription("gemini-2.0-flash")
        .call(Crig::TranscriptionRequest.new("abc".to_slice, "speech.unknown"))
    end
    error.kind.should eq(Crig::ErrorKind::ProviderResponse)
    error.provider_response_status.should eq(400)
    error.provider_response_body.should eq(%({"error":"bad transcription"}))

    http_server.close
  end
end

describe Crig::Providers::Gemini::GenerateContentResponse do
  it "deserializes a stream response with single text part" do
    response = Crig::Providers::Gemini::GenerateContentResponse.from_json(%({
      "candidates":[{
        "content":{"parts":[{"text":"Hello, world!"}],"role":"model"},
        "finishReason":"STOP"
      }],
      "usageMetadata":{"promptTokenCount":10,"candidatesTokenCount":5,"totalTokenCount":15}
    }))

    response.candidates.size.should eq(1)
    response.candidates.first.finish_reason.not_nil!.stop?.should be_true
    response.candidates.first.content.not_nil!.parts.size.should eq(1)
    response.candidates.first.content.not_nil!.parts.first.part.text.should eq("Hello, world!")
  end

  it "deserializes a stream response with multiple text parts" do
    response = Crig::Providers::Gemini::GenerateContentResponse.from_json(%({
      "candidates":[{
        "content":{"parts":[{"text":"Hello, "},{"text":"world!"},{"text":" How are you?"}],"role":"model"},
        "finishReason":"STOP"
      }],
      "usageMetadata":{"promptTokenCount":10,"candidatesTokenCount":8,"totalTokenCount":18}
    }))

    parts = response.candidates.first.content.not_nil!.parts
    parts.map { |part| part.part.text }.should eq(["Hello, ", "world!", " How are you?"])
  end

  it "deserializes a stream response with multiple tool calls" do
    response = Crig::Providers::Gemini::GenerateContentResponse.from_json(%({
      "candidates":[{
        "content":{
          "parts":[
            {"functionCall":{"name":"get_weather","args":{"city":"San Francisco"}}},
            {"functionCall":{"name":"get_temperature","args":{"location":"New York"}}}
          ],
          "role":"model"
        },
        "finishReason":"STOP"
      }],
      "usageMetadata":{"promptTokenCount":50,"candidatesTokenCount":20,"totalTokenCount":70}
    }))

    parts = response.candidates.first.content.not_nil!.parts
    parts[0].part.function_call.not_nil!.name.should eq("get_weather")
    parts[1].part.function_call.not_nil!.name.should eq("get_temperature")
  end

  it "deserializes a stream response with mixed parts" do
    response = Crig::Providers::Gemini::GenerateContentResponse.from_json(%({
      "candidates":[{
        "content":{
          "parts":[
            {"text":"Let me think about this...","thought":true},
            {"text":"Here's my response: "},
            {"functionCall":{"name":"search","args":{"query":"rust async"}}},
            {"text":"I found the answer!"}
          ],
          "role":"model"
        },
        "finishReason":"STOP"
      }],
      "usageMetadata":{"promptTokenCount":100,"candidatesTokenCount":50,"thoughtsTokenCount":15,"totalTokenCount":165}
    }))

    parts = response.candidates.first.content.not_nil!.parts
    parts.size.should eq(4)
    parts[0].thought.should be_true
    parts[0].part.text.should eq("Let me think about this...")
    parts[1].part.text.should eq("Here's my response: ")
    parts[2].part.function_call.not_nil!.name.should eq("search")
    parts[3].part.text.should eq("I found the answer!")
  end

  it "deserializes a stream response with empty parts" do
    response = Crig::Providers::Gemini::GenerateContentResponse.from_json(%({
      "candidates":[{
        "content":{"parts":[],"role":"model"},
        "finishReason":"STOP"
      }],
      "usageMetadata":{"promptTokenCount":10,"candidatesTokenCount":0,"totalTokenCount":10}
    }))

    response.candidates.first.content.not_nil!.parts.should be_empty
  end
end

describe Crig::Providers::Together::ApiErrorResponse do
  it "formats provider errors with the upstream code prefix" do
    Crig::Providers::Together::ApiErrorResponse.new("bad request", "invalid_request_error").message
      .should eq("Code `invalid_request_error`: bad request")
  end
end

describe Crig::Providers::Together::Client do
  it "initializes directly and from the builder" do
    direct = Crig::Providers::Together::Client.new("dummy-key")
    built = Crig::Providers::Together::Client.builder.api_key("dummy-key").build

    direct.api_key.token.should eq("dummy-key")
    built.api_key.token.should eq("dummy-key")
    built.base_url.should eq(Crig::Providers::Together::TOGETHER_AI_BASE_URL)
  end
end

describe Crig::Providers::Gemini::EmbeddingModel do
  it "posts the wire's batch embed request and returns embeddings" do
    requests = [] of JSON::Any
    http_server = HTTP::Server.new do |context|
      requests << JSON.parse(context.request.body.not_nil!.gets_to_end)
      context.response.status_code = 200
      context.response.content_type = "application/json"
      context.response.print(%({
        "embeddings":[
          {"values":[0.1,0.2]},
          {"values":[0.3,0.4]}
        ]
      }))
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Gemini::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    model = client.embedding_model_with_ndims(Crig::Providers::Gemini::EMBEDDING_004, 2)
    embeddings = model.embed_texts(["hello", "world"])

    embeddings.map(&.document).should eq(["hello", "world"])
    embeddings[0].vec.should eq([0.1, 0.2])
    embeddings[1].vec.should eq([0.3, 0.4])

    payload = requests.first
    payload["requests"].as_a.size.should eq(2)
    payload["requests"].as_a.first["model"].as_s.should eq("models/#{Crig::Providers::Gemini::EMBEDDING_004}")
    payload["requests"].as_a.first["content"]["parts"].as_a.first["text"].as_s.should eq("hello")
    # Upstream's recorded batch: the snake_case field, and no `taskType`.
    payload["requests"].as_a.first["output_dimensionality"].as_i.should eq(2)
    payload["requests"].as_a.first.as_h.has_key?("taskType").should be_false

    http_server.close
  end

  it "uses default and explicit embedding dimensions like upstream" do
    client = Crig::Providers::Gemini::Client.new("test-key")

    default_model = client.embedding_model(Crig::Providers::Gemini::EMBEDDING_001)
    explicit_model = client.embedding_model_with_ndims(Crig::Providers::Gemini::EMBEDDING_001, 256)

    default_model.ndims.should eq(3072)
    explicit_model.ndims.should eq(256)
    default_model.max_documents.should eq(1024)
  end
end

describe Crig::Completion::ToolResultContent, tags: %w[completion content] do
  it "parses image json tool output" do
    result = Crig::Completion::ToolResultContent.from_tool_output(%({"type":"image","data":"base64data==","mimeType":"image/jpeg"}))

    result.len.should eq(1)
    item = result.first
    item.kind.image?.should be_true
    image = item.image.not_nil!
    image.data.kind.base64?.should be_true
    image.data.string_value.should eq("base64data==")
    image.media_type.should eq(Crig::Completion::ImageMediaType::JPEG)
  end

  it "parses hybrid response and image tool output" do
    result = Crig::Completion::ToolResultContent.from_tool_output(%({
      "response": {"status": "ok", "count": 42},
      "parts": [
        {"type": "image", "data": "imgdata1==", "mimeType": "image/png"},
        {"type": "image", "data": "https://example.com/img.jpg", "mimeType": "image/jpeg"}
      ]
    }))

    result.len.should eq(3)
    items = result.to_a
    items[0].kind.text?.should be_true
    items[0].text.not_nil!.text.includes?("status").should be_true
    items[1].kind.image?.should be_true
    items[1].image.not_nil!.data.kind.base64?.should be_true
    items[2].kind.image?.should be_true
    items[2].image.not_nil!.data.kind.url?.should be_true
  end
end

describe Crig::Providers::Gemini::CompletionModel do
  it "posts generate-content requests and returns converted assistant content" do
    requests = [] of JSON::Any
    http_server = HTTP::Server.new do |context|
      requests << JSON.parse(context.request.body.not_nil!.gets_to_end)
      context.response.status_code = 200
      context.response.content_type = "application/json"
      context.response.print(%({
        "responseId":"resp_123",
        "candidates":[{
          "content":{"parts":[{"text":"hello"}],"role":"model"},
          "finishReason":"Stop"
        }],
        "usageMetadata":{
          "promptTokenCount":2,
          "candidatesTokenCount":1,
          "totalTokenCount":3
        }
      }))
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Gemini::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    model = client.completion_model(Crig::Providers::Gemini::GEMINI_2_0_FLASH)
    response = model.completion(model.completion_request("Hello").build)

    response.choice.first.text.not_nil!.text.should eq("hello")
    response.usage.total_tokens.should eq(3)
    requests.first["contents"].as_a.first["parts"].as_a.first["text"].as_s.should eq("Hello")

    http_server.close
  end

  it "parses streaming text, reasoning, and tool call chunks" do
    requests = [] of JSON::Any
    http_server = HTTP::Server.new do |context|
      requests << JSON.parse(context.request.body.not_nil!.gets_to_end)
      context.response.status_code = 200
      context.response.content_type = "text/event-stream"
      context.response.print <<-SSE
data: {"candidates":[{"content":{"parts":[{"text":"thinking","thought":true}],"role":"model"}}],"usageMetadata":{"promptTokenCount":3,"totalTokenCount":3}}

data: {"candidates":[{"content":{"parts":[{"functionCall":{"name":"search","args":{"query":"rust"}}}],"role":"model"}}],"usageMetadata":{"promptTokenCount":3,"totalTokenCount":3}}

data: {"candidates":[{"content":{"parts":[{"text":"done"}],"role":"model"},"finishReason":"Stop"}],"usageMetadata":{"promptTokenCount":3,"candidatesTokenCount":2,"thoughtsTokenCount":1,"totalTokenCount":6}}


SSE
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Gemini::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    response = client.completion_model(Crig::Providers::Gemini::GEMINI_2_0_FLASH).stream(
      Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Search").build
    )

    items = [] of Crig::Streaming::StreamEvent
    response.each_item do |item|
      if event = item.event
        items << event
      end
    end

    items.any? { |item| item.event.reasoning? && item.text == "thinking" }.should be_true
    items.any? { |item| item.event.text? && item.text == "done" }.should be_true
    items.any? { |item| item.event.end? && item.content.try(&.tool_call).try(&.function.name) == "search" }.should be_true
    response.finish.usage.total_tokens.should eq(6)
    requests.first["contents"].as_a.first["parts"].as_a.first["text"].as_s.should eq("Search")

    http_server.close
  end

  it "creates a request body with documents" do
    model = Crig::Providers::Gemini::CompletionModel.new(Crig::Providers::Gemini::Client.new("dummy-key"), Crig::Providers::Gemini::GEMINI_2_0_FLASH)
    request = Crig::Completion::Request::CompletionRequestBuilder
      .from_prompt("What are my notes about?")
      .preamble("You are a helpful assistant")
      .document(Crig::Completion::Request::Document.new("doc1", "Note: first.md\nContent: First note"))
      .document(Crig::Completion::Request::Document.new("doc2", "Note: second.md\nContent: Second note"))
      .build

    body = ::GeminiNative.body(request, model.model)

    body["contents"].as_a.size.should eq(1)
    body["contents"].as_a[0]["role"].as_s.should eq("user")
    body["contents"].as_a[0]["parts"].as_a.size.should eq(3)
    body["contents"].as_a[0]["parts"].as_a.first(2).each do |part|
      part["text"].as_s?.should_not be_nil
      part["text"].as_s.includes?("Note:").should be_true
      part["text"].as_s.includes?("Content:").should be_true
    end
    body["contents"][0]["role"].as_s.should eq("user")
    body["contents"][0]["parts"][2]["text"].as_s.should eq("What are my notes about?")
    body["systemInstruction"]["role"].as_s.should eq("model")
  end

  it "creates a request body without documents" do
    model = Crig::Providers::Gemini::CompletionModel.new(Crig::Providers::Gemini::Client.new("dummy-key"), Crig::Providers::Gemini::GEMINI_2_0_FLASH)
    request = Crig::Completion::Request::CompletionRequestBuilder
      .from_prompt("Hello")
      .preamble("You are a helpful assistant")
      .build

    body = ::GeminiNative.body(request, model.model)

    body["contents"].as_a.size.should eq(1)
    body["contents"].as_a[0]["role"].as_s.should eq("user")
    body["contents"].as_a[0]["parts"].as_a[0]["text"].as_s.should eq("Hello")
    body["systemInstruction"]["parts"][0]["text"].as_s.should eq("You are a helpful assistant")
  end
end
