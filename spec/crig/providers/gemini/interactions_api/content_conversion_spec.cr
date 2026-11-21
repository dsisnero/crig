require "../../../../spec_helper"

# The Interactions route's content conversion (upstream
# `providers/gemini/interactions_api/tests.rs`, #2538): what a tool result
# states on the wire, and the name and call id it carries. A tool result is the
# one conversion whose value shape is not simply its input, because the wire
# reads a text block as a multimodal response.
private def content_conversion_body(history : Array(Crig::Completion::Message)) : JSON::Any
  body = Crig::Providers::Gemini::Interactions.create_request_body(
    "gemini-2.5-flash",
    Crig::Completion::Request::CompletionRequest.new(chat_history: history),
    nil,
  )
  JSON.parse(body.to_json)
end

private def content_conversion_result(
  content : Array(Crig::Completion::ToolResultContent),
  name : String = "get_weather",
  call : String = "call-123",
  provider : Crig::Completion::ProviderCallId? = nil,
) : Crig::Providers::Gemini::Interactions::FunctionResultContent
  message = Crig::Completion::Message.user(
    Crig::Completion::UserContent.new(
      Crig::Completion::UserContent::Kind::ToolResult,
      tool_result: Crig::Completion::ToolResult.new(call, name, content, provider),
    ),
  )
  steps = Crig::Providers::Gemini::Interactions::Step.from_message(message)
  steps.first.item.not_nil!.function_result.not_nil!
end

private def content_conversion_call(item_id : String?, call_id : String, name : String) : Crig::Completion::Message
  function = Crig::Completion::ToolFunction.new(name, JSON.parse("{}"))
  call = if item_id
           Crig::Completion::ToolCall.from_dual_wire(item_id, call_id, function)
         else
           Crig::Completion::ToolCall.new(call_id, function, provider: Crig::Completion::ProviderCallId.new(call_id))
         end
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant,
    [Crig::Completion::AssistantContent.new(
      Crig::Completion::AssistantContent::Kind::ToolCall,
      tool_call: call,
    ).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
  )
end

private def content_conversion_result_message(item_id : String?, call_id : String, name : String) : Crig::Completion::Message
  Crig::Completion::Message.user(
    Crig::Completion::UserContent.new(
      Crig::Completion::UserContent::Kind::ToolResult,
      tool_result: Crig::Completion::ToolResult.new(
        item_id || call_id,
        name,
        [Crig::Completion::ToolResultContent.text("out")],
        Crig::Completion::ProviderCallId.new(call_id, item_id),
      ),
    ),
  )
end

describe "Gemini's Interactions content conversion" do
  it "serializes the executed name, not an identifier" do
    body = content_conversion_body([
      # A driver-built result carries the executed name (a repair hook renamed
      # the call: `sum` ran, not `add`).
      content_conversion_call(nil, "call_1", "sum"),
      content_conversion_result_message(nil, "call_1", "sum"),
      # An OpenAI-shaped correlator travels as the call id while the required
      # `name` field carries the executed name.
      content_conversion_call(nil, "call_abc", "get_weather"),
      content_conversion_result_message(nil, "call_abc", "get_weather"),
      # A dual-identifier result keeps the correlator on the wire and the
      # executed name in `name`.
      content_conversion_call("fc_1", "call_9", "get_time"),
      content_conversion_result_message("fc_1", "call_9", "get_time"),
    ])

    names = [] of String
    call_ids = [] of String
    content_conversion_visit(body["input"], names, call_ids)

    names.should eq(["sum", "get_weather", "get_time"])
    call_ids.should eq(["call_1", "call_abc", "call_9"])
  end

  it "preserves text and json types across several result items" do
    result = content_conversion_result([
      Crig::Completion::ToolResultContent.text(%({"status":"literal"})),
      Crig::Completion::ToolResultContent.json(JSON.parse(%({"status":"structured"}))),
    ])

    expected = JSON.parse(%([
      { "type": "text", "text": "{\\"status\\":\\"literal\\"}" },
      { "type": "text", "text": "{\\"status\\":\\"structured\\"}" }
    ]))
    result.result.should eq(expected)
    result.name.should eq("get_weather")
    result.call_id.should eq("call-123")
  end

  it "keeps a single text or json item scalar" do
    cases = [
      {Crig::Completion::ToolResultContent.text(%({"status":"literal"})), JSON.parse(%("{\\"status\\":\\"literal\\"}"))},
      {Crig::Completion::ToolResultContent.json(JSON.parse(%({"status":"structured"}))), JSON.parse(%({"status":"structured"}))},
      {Crig::Completion::ToolResultContent.json(JSON.parse(%("structured string"))), JSON.parse(%("structured string"))},
      # A scalar is wrapped as the generate wire wraps it: as a text block it
      # would be a multimodal response, which the models refuse.
      {Crig::Completion::ToolResultContent.json(JSON.parse("42")), JSON.parse(%({"result": 42}))},
      {Crig::Completion::ToolResultContent.json(JSON.parse("[1, 2]")), JSON.parse(%({"result": [1, 2]}))},
    ]

    cases.each do |(item, expected)|
      content_conversion_result([item]).result.should eq(expected)
    end
  end

  it "uses tagged content for a rich single item" do
    image = Crig::Completion::ToolResultContent.image_base64(
      "image-data",
      Crig::Completion::ImageMediaType::PNG,
      nil,
    )

    content_conversion_result([image]).result.should eq(
      JSON.parse(%([{ "type": "image", "data": "image-data", "mime_type": "image/png" }])),
    )
  end

  it "serializes images and text as ordered tagged content" do
    result = content_conversion_result(
      [
        Crig::Completion::ToolResultContent.image_base64(
          "first-image",
          Crig::Completion::ImageMediaType::PNG,
          nil,
        ),
        Crig::Completion::ToolResultContent.text("between-images"),
        Crig::Completion::ToolResultContent.new(
          Crig::Completion::ToolResultContent::Kind::Image,
          image: Crig::Completion::Image.new(
            Crig::Completion::DocumentSourceKind.url("https://example.com/second.jpg"),
            Crig::Completion::ImageMediaType::JPEG,
          ),
        ),
      ],
      name: "render",
      call: "call-image",
    )

    result.result.should eq(JSON.parse(%([
      { "type": "image", "data": "first-image", "mime_type": "image/png" },
      { "type": "text", "text": "between-images" },
      { "type": "image", "uri": "https://example.com/second.jpg", "mime_type": "image/jpeg" }
    ])))
  end
end

private def content_conversion_visit(value : JSON::Any, names : Array(String), call_ids : Array(String)) : Nil
  case value.raw
  when Array
    value.as_a.each { |entry| content_conversion_visit(entry, names, call_ids) }
  when Hash
    object = value.as_h
    if object["type"]?.try(&.as_s?) == "function_result"
      object["name"]?.try(&.as_s?).try { |name| names << name }
      object["call_id"]?.try(&.as_s?).try { |call_id| call_ids << call_id }
    end
    object.each_value { |entry| content_conversion_visit(entry, names, call_ids) }
  end
end
