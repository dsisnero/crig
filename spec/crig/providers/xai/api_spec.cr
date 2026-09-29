require "../../../spec_helper"

describe Crig::Providers::XAI::Message do
  it "serializes redacted reasoning as encrypted content without leaking it into summary text" do
    reasoning = Crig::Completion::Reasoning.new(
      [
        Crig::Completion::ReasoningContent.text("explain"),
        Crig::Completion::ReasoningContent.redacted("opaque-redacted"),
      ],
      "rs_2"
    )
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.new(Crig::Completion::AssistantContent::Kind::Reasoning, reasoning: reasoning)
      ),
      "assistant_2"
    )

    items = Crig::Providers::XAI::Message.from_completion_message(message)
    items.size.should eq(1)
    item = items.first
    item.kind.should eq(Crig::Providers::XAI::Message::Kind::Reasoning)
    item.summary.not_nil!.map(&.text).should eq(["explain"])
    item.encrypted_content.should eq("opaque-redacted")
  end

  it "roundtrips empty reasoning content without error" do
    reasoning = Crig::Completion::Reasoning.new([] of Crig::Completion::ReasoningContent, "rs_empty")
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.new(Crig::Completion::AssistantContent::Kind::Reasoning, reasoning: reasoning)
      ),
      "assistant_2b"
    )

    items = Crig::Providers::XAI::Message.from_completion_message(message)
    items.size.should eq(1)
    items.first.id.should eq("rs_empty")
    items.first.summary.not_nil!.should be_empty
    items.first.encrypted_content.should be_nil
  end

  it "drops assistant reasoning with no provider id from request input" do
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.reasoning("thinking")
      ),
      "assistant_no_reasoning_id"
    )

    items = Crig::Providers::XAI::Message.from_completion_message(message)

    items.any?(&.kind.reasoning?).should be_false
  end

  it "uses snake_case message type tags" do
    function_call = Crig::Providers::XAI::Message.function_call("call_1", "tool_name", %({"arg":1}))
    user_message = Crig::Providers::XAI::Message.user("hello")

    function_call.to_json_value["type"].as_s.should eq("function_call")
    user_message.to_json_value["type"].as_s.should eq("message")
  end

  it "replays minted handles for user tool results with no provider call id" do
    message = Crig::Completion::Message.tool_result("tool_1", "result payload")

    items = Crig::Providers::XAI::Message.from_completion_message(message)

    items.first.kind.function_call_output?.should be_true
    items.first.call_id.not_nil!.should_not be_empty
    items.first.output.should eq("result payload")
  end

  it "replays minted handles for assistant tool calls with no provider call id" do
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.tool_call("tool_1", "my_tool", JSON.parse(%({"arg":"value"})))
      ),
      "assistant_3"
    )

    items = Crig::Providers::XAI::Message.from_completion_message(message)

    items.first.kind.function_call?.should be_true
    items.first.call_id.not_nil!.should_not be_empty
    items.first.name.should eq("my_tool")
  end

  it "preserves mixed user content order around JSON tool results" do
    tool_result = Crig::Completion::ToolResult.new(
      "result-id",
      "tool",
      [Crig::Completion::ToolResultContent.json(JSON.parse(%({"ok":true})))],
      Crig::Completion::ProviderCallId.new("call-id"),
    )
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      [
        Crig::Completion::UserContent.text("before").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        Crig::Completion::UserContent.new(Crig::Completion::UserContent::Kind::ToolResult, tool_result: tool_result).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        Crig::Completion::UserContent.text("after").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
      ],
    )

    items = Crig::Providers::XAI::Message.from_completion_message(message)

    items.map(&.kind).should eq([
      Crig::Providers::XAI::Message::Kind::Message,
      Crig::Providers::XAI::Message::Kind::FunctionCallOutput,
      Crig::Providers::XAI::Message::Kind::Message,
    ])
    items[0].content.not_nil!.to_json_value.as_s.should eq("before")
    items[1].call_id.should eq("call-id")
    items[1].output.should eq(%({"ok":true}))
    items[2].content.not_nil!.to_json_value.as_s.should eq("after")
  end
end

describe Crig::Providers::XAI::ApiResponse do
  it "wraps success and error payloads with the typed helper" do
    ok = Crig::Providers::XAI::ApiResponse(String).from_json_value(JSON.parse(%({"value":"ok"}))) do |value|
      value["value"].as_s
    end
    err = Crig::Providers::XAI::ApiResponse(String).from_json_value(
      JSON.parse(%({"error":"bad request","code":"invalid_request"}))
    ) do |_value|
      raise "should not be called"
    end

    ok.ok.should eq("ok")
    ok.error.should be_nil
    err.ok.should be_nil
    err.error.not_nil!.message.should eq("Code `invalid_request`: bad request")
  end
end

describe Crig::Providers::XAI::ContentItem do
  it "serializes text, image, and file payloads" do
    text = Crig::Providers::XAI::ContentItem.text("hello").to_json_value
    image = Crig::Providers::XAI::ContentItem.image("https://example.com/cat.png", "high").to_json_value
    file = Crig::Providers::XAI::ContentItem.file(file_url: "https://example.com/doc.pdf").to_json_value

    text["type"].as_s.should eq("input_text")
    text["text"].as_s.should eq("hello")
    image["type"].as_s.should eq("input_image")
    image["image_url"].as_s.should eq("https://example.com/cat.png")
    image["detail"].as_s.should eq("high")
    file["type"].as_s.should eq("input_file")
    file["file_url"].as_s.should eq("https://example.com/doc.pdf")
  end
end

describe Crig::Providers::XAI::Content do
  it "serializes text and array multimodal content" do
    text = Crig::Providers::XAI::Content.text("hello").to_json_value
    array = Crig::Providers::XAI::Content.array([
      Crig::Providers::XAI::ContentItem.text("hello"),
      Crig::Providers::XAI::ContentItem.image("https://example.com/cat.png"),
    ]).to_json_value

    text.as_s.should eq("hello")
    array.as_a.map { |entry| entry["type"].as_s }.should eq(["input_text", "input_image"])
  end
end

describe Crig::Providers::XAI::XAICompletionRequest do
  it "serializes a specific tool choice in Responses format" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Use a tool.")
      .tool(Crig::Completion::ToolDefinition.new("alpha", "Alpha", JSON.parse(%({"type":"object"}))))
      .tool_choice(Crig::Completion::ToolChoice.specific(["alpha"]))
      .build

    payload = Crig::Providers::XAI::XAICompletionRequest.from_request(Crig::Providers::XAI::GROK_4, request).to_json_value
    payload["tool_choice"].should eq(JSON.parse(%({"type":"function","name":"alpha"})))
  end

  it "includes normalized documents in request input" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("What does glarb-glarb mean?")
      .document(Crig::Completion::Request::Document.new("doc_1", "Definition of glarb-glarb: an ancient tool."))
      .build

    input = Crig::Providers::XAI::XAICompletionRequest
      .from_request(Crig::Providers::XAI::GROK_4, request)
      .to_json_value["input"].as_a

    input.any? { |message| message.to_json.includes?("glarb-glarb") }.should be_true
  end

  it "places normalized documents after leading system messages" do
    document = Crig::Completion::Request::Document.new("doc_1", "Definition of glarb-glarb: an ancient tool.")
    request = Crig::Completion::Request::CompletionRequest.new(
      [
        Crig::Completion::Message.system("System prompt"),
        Crig::Completion::Message.assistant("Earlier assistant turn"),
        Crig::Completion::Message.system("Mid-conversation instruction"),
        Crig::Completion::Message.user("What is glarb-glarb?"),
      ],
      documents: [document],
    )

    input = Crig::Providers::XAI::XAICompletionRequest
      .from_request(Crig::Providers::XAI::GROK_4, request)
      .to_json_value["input"].as_a

    input.size.should eq(5)
    input.map { |message| message["role"].as_s }.should eq(["system", "user", "assistant", "system", "user"])
    input[1].to_json.should contain("<file id: doc_1>")
    input.count { |message| message.to_json.includes?("<file id: doc_1>") }.should eq(1)
  end

  it "normalizes strict function tools from request and additional parameters" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Use one of the tools.")
      .tool(Crig::Completion::ToolDefinition.new("request_tool", "Request tool", JSON.parse(%({"type":"object","properties":{"request":{"type":"string"}}}))))
      .additional_params(JSON.parse(%({"tools":[{"type":"function","name":"additional_tool","description":"Additional tool","parameters":{"type":"object","properties":{"additional":{"type":"string"}}}},{"type":"web_search"}]})))
      .build

    tools = Crig::Providers::XAI::XAICompletionRequest
      .from_request(Crig::Providers::XAI::GROK_4, request, strict_tools: true)
      .to_json_value["tools"].as_a

    tools.size.should eq(3)
    tools.select { |tool| tool["type"].as_s == "function" }.each do |tool|
      tool["strict"].as_bool.should be_true
      parameters = tool["parameters"]
      parameters["additionalProperties"].as_bool.should be_false
      parameters["required"].as_a.size.should eq(1)
    end
    tools[2].should eq(JSON.parse(%({"type":"web_search"})))
  end
end
