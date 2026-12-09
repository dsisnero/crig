require "../../spec_helper"

# The semantic-convention content DTOs (upstream
# `telemetry::input_messages`/`output_messages`, #2390): the shapes recorded on
# `gen_ai.input.messages` and `gen_ai.output.messages` when content telemetry
# is explicitly enabled.
private alias SemanticContent = Crig::Telemetry::SemanticContent
private alias ContentMessage = Crig::Completion::Message
private alias ContentPart = Crig::Completion::AssistantContent
private alias ContentUserPart = Crig::Completion::UserContent

private def semantic_parts(json : String) : JSON::Any
  JSON.parse(json)
end

# The first message's parts, parsed.
private def semantic_input_parts(messages : Array(ContentMessage)) : JSON::Any
  JSON.parse(SemanticContent.input_messages(messages))[0]["parts"]
end

describe Crig::Telemetry::SemanticContent do
  # upstream `content_attributes_follow_gen_ai_semantic_convention_json_shapes`
  it "serializes system, user and tool-result input messages" do
    messages = [
      ContentMessage.system("follow policy"),
      ContentMessage.user("hello"),
      ContentMessage.tool_result(Crig::Completion::CallId.from_wire("call_1"), "tool", "sunny"),
    ]

    semantic_parts(SemanticContent.input_messages(messages)).should eq(
      JSON.parse(%([
        {"role":"system","parts":[{"type":"text","content":"follow policy"}]},
        {"role":"user","parts":[{"type":"text","content":"hello"}]},
        {"role":"user","parts":[{"type":"tool_call_response","id":"call_1","response":"sunny"}]}
      ]))
    )
  end

  it "serializes a tool call output with its finish reason" do
    content = [ContentPart.tool_call("call_1", "weather", JSON.parse(%({"city":"Paris"})))]

    semantic_parts(SemanticContent.output_messages(content)).should eq(
      JSON.parse(%([
        {
          "role":"assistant",
          "parts":[{"type":"tool_call","id":"call_1","name":"weather","arguments":{"city":"Paris"}}],
          "finish_reason":"tool_call"
        }
      ]))
    )
  end

  it "never claims a clean stop for a text-only output" do
    semantic_parts(SemanticContent.output_messages([ContentPart.text("done")])).should eq(
      JSON.parse(%([
        {"role":"assistant","parts":[{"type":"text","content":"done"}],"finish_reason":"unknown"}
      ]))
    )
  end

  it "states media parts by their source" do
    image_parts = [
      ContentUserPart.image_url("https://example.test/cat.png", Crig::Completion::ImageMediaType::PNG),
      ContentUserPart.image_base64("AAA", Crig::Completion::ImageMediaType::JPEG),
      ContentUserPart.new(
        ContentUserPart::Kind::Image,
        image: Crig::Completion::Image.new(
          Crig::Completion::DocumentSourceKind.file_id("file-1"),
          Crig::Completion::ImageMediaType::PNG,
        ),
      ),
      ContentUserPart.new(
        ContentUserPart::Kind::Image,
        image: Crig::Completion::Image.new(
          Crig::Completion::DocumentSourceKind.raw(Bytes[1, 2, 3]),
          Crig::Completion::ImageMediaType::PNG,
        ),
      ),
      ContentUserPart.new(
        ContentUserPart::Kind::Image,
        image: Crig::Completion::Image.new(
          Crig::Completion::DocumentSourceKind.unknown,
        ),
      ),
    ]

    semantic_input_parts([ContentMessage.user(image_parts)]).should eq(
      JSON.parse(%([
        {"type":"uri","mime_type":"image/png","modality":"image","uri":"https://example.test/cat.png"},
        {"type":"blob","mime_type":"image/jpeg","modality":"image","content":"AAA"},
        {"type":"file","mime_type":"image/png","modality":"image","file_id":"file-1"},
        {"type":"blob","mime_type":"image/png","modality":"image","content":"AQID"}
      ]))
    )
  end

  it "states a document's inline string as text" do
    document = Crig::Completion::Document.new(
      Crig::Completion::DocumentSourceKind.string("inline document"),
      Crig::Completion::DocumentMediaType::TXT,
    )
    parts = semantic_input_parts([
      ContentMessage.user([ContentUserPart.new(ContentUserPart::Kind::Document, document: document)]),
    ])

    parts.should eq(JSON.parse(%([{"type":"text","content":"inline document"}])))
  end

  it "states a tool result's multiple contents as an array" do
    result = ContentUserPart.tool_result(
      Crig::Completion::CallId.from_wire("call_1"),
      "tool",
      [
        Crig::Completion::ToolResultContent.text("first"),
        Crig::Completion::ToolResultContent.json(JSON.parse(%({"ok":true}))),
      ] of Crig::Completion::ToolResultContent,
    )

    semantic_input_parts([ContentMessage.user([result])]).should eq(
      JSON.parse(%([
        {"type":"tool_call_response","id":"call_1","response":["first",{"ok":true}]}
      ]))
    )
  end

  it "states each reasoning content kind" do
    reasoning = Crig::Completion::Reasoning.new("thinking")
    content = [ContentPart.new(ContentPart::Kind::Reasoning, reasoning: reasoning)]

    # The canonical block states its text once: the provider's own parts live
    # in its provider item, never in telemetry.
    semantic_parts(SemanticContent.output_messages(content))[0]["parts"].should eq(
      JSON.parse(%([{"type":"reasoning","content":"thinking"}]))
    )
  end

  # upstream `TelemetryPart::Opaque`: a provider-only item is named by its own
  # `type` and carries no payload — the payload is the provider's, not content —
  # and an item that names no type says `unknown`.
  it "names a provider-only output item by its kind, and nothing else" do
    native = Crig::Completion::Opaque.new(JSON.parse(%({"type":"code_execution","id":"e1"})), true)
    untyped = Crig::Completion::Opaque.new(JSON.parse(%({"id":"e2"})), true)
    content = [
      ContentPart.new(ContentPart::Kind::Opaque, opaque: native),
      ContentPart.new(ContentPart::Kind::Opaque, opaque: untyped),
    ]

    semantic_parts(SemanticContent.output_messages(content))[0]["parts"].should eq(
      JSON.parse(%([
        {"type":"opaque","kind":"code_execution"},
        {"type":"opaque","kind":"unknown"}
      ]))
    )
  end

  it "records the DTOs on a span only when content telemetry is enabled" do
    subscriber = with_span_capture do |_capture|
      inner = Tracing::Span.new(Tracing::Metadata.new("chat", "test", Tracing::Level::INFO))
      span = Crig::Telemetry::Span.new(inner)
      span.record_model_input([ContentMessage.user("hello")], true)
      span.record_model_output([ContentPart.text("done")], true)
      span.record_model_input([ContentMessage.user("hidden")], false)
    end

    fields = subscriber.records.map { |(_name, field, value)| {field, value} }
    input = fields.find { |(field, _)| field == "gen_ai.input.messages" }.not_nil![1]
    output = fields.find { |(field, _)| field == "gen_ai.output.messages" }.not_nil![1]

    input.should contain("hello")
    input.should_not contain("hidden")
    output.should contain("done")
  end
end
