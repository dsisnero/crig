require "../../../spec_helper"

describe Crig::Providers::Cohere::Usage do
  it "normalizes a tool-call response with its identity and finish reason" do
    response = Crig::Providers::Cohere::CompletionResponse.from_json_value(JSON.parse(%({
      "id":"abc123",
      "message":{"role":"assistant","tool_calls":[{
        "id":"subtract_1",
        "type":"function",
        "function":{"name":"subtract","arguments":"{\\"x\\":5,\\"y\\":2}"}
      }]},
      "finish_reason":"TOOL_CALL",
      "usage":{"tokens":{"input_tokens":10,"output_tokens":4}}
    })))

    normalized = response.to_crig_response

    normalized.provider.should eq("cohere")
    normalized.response_id.should eq("abc123")
    normalized.model.should be_nil
    normalized.finish_reason.not_nil!.kind.tool_calls?.should be_true
    normalized.usage.should eq(Crig::Completion::Usage.new(input_tokens: 10, output_tokens: 4, total_tokens: 14))
  end

  it "maps every documented Cohere finish reason" do
    {
      "COMPLETE"      => Crig::Completion::FinishReason::Kind::Stop,
      "STOP_SEQUENCE" => Crig::Completion::FinishReason::Kind::Stop,
      "MAX_TOKENS"    => Crig::Completion::FinishReason::Kind::Length,
      "ERROR"         => Crig::Completion::FinishReason::Kind::Other,
    }.each do |wire_reason, expected_kind|
      response = Crig::Providers::Cohere::CompletionResponse.from_json_value(JSON.parse(%({
        "id":"response-1",
        "finish_reason":"#{wire_reason}",
        "message":{"role":"assistant","content":[{"type":"text","text":"hi"}]}
      })))

      response.to_crig_response.finish_reason.not_nil!.kind.should eq(expected_kind)
    end
  end

  it "normalizes token usage and carries Cohere cached input tokens" do
    usage = Crig::Providers::Cohere::Usage.from_json(%({
      "billed_units":{"input_tokens":135,"output_tokens":24},
      "cached_tokens":112,
      "tokens":{"input_tokens":1610,"output_tokens":56}
    }))

    normalized = usage.completion_usage
    normalized.input_tokens.should eq(1610)
    normalized.output_tokens.should eq(56)
    normalized.total_tokens.should eq(1666)
    normalized.cached_input_tokens.should eq(112)
  end

  it "does not report cached input without Cohere token counts" do
    usage = Crig::Providers::Cohere::Usage.from_json(%({"cached_tokens":512}))

    usage.completion_usage.should eq(Crig::Completion::Usage.new)
  end

  it "retains unknown Cohere finish reasons verbatim" do
    response = Crig::Providers::Cohere::CompletionResponse.from_json_value(JSON.parse(%({
      "id":"response-1",
      "finish_reason":"ERROR_TOXIC",
      "message":{"role":"assistant","content":[{"type":"text","text":"hi"}]}
    })))

    response.finish_reason.to_wire.should eq("ERROR_TOXIC")
    response.finish_reason.other?.should be_true
    response.to_crig_response.finish_reason.not_nil!.to_wire.should eq("ERROR_TOXIC")
  end
end

describe Crig::Providers::Cohere::ToolResultContent do
  it "serializes Cohere tool-result variants with their wire type" do
    text = Crig::Providers::Cohere::ToolResultContent.text("-3")
    document = Crig::Providers::Cohere::ToolResultContent.document(
      Crig::Providers::Cohere::Document.new("doc_1", {"text" => JSON::Any.new("-3")})
    )

    JSON.parse(text.to_json)["type"].as_s.should eq("text")
    document_json = JSON.parse(document.to_json)
    document_json["type"].as_s.should eq("document")
    document_json["document"]["id"].as_s.should eq("doc_1")
  end
end

describe Crig::Providers::Cohere::UserContent do
  it "serializes Cohere image URLs as structured image_url content" do
    content = Crig::Providers::Cohere::UserContent.image_url("https://example.com/cat.png")
    payload = JSON.parse(content.to_json)

    payload["type"].as_s.should eq("image_url")
    payload["image_url"]["url"].as_s.should eq("https://example.com/cat.png")
  end
end

describe Crig::Providers::Cohere::Source do
  it "serializes citation source payloads as objects" do
    source = Crig::Providers::Cohere::Source.new(
      Crig::Providers::Cohere::Source::Kind::Document,
      "doc_1",
      {"title" => JSON::Any.new("Notes")}
    )
    payload = JSON.parse(source.to_json)

    payload["type"].as_s.should eq("document")
    payload["document"]["title"].as_s.should eq("Notes")
  end
end

describe Crig::Providers::Cohere::CohereCompletionRequest do
  it "serializes request documents in Cohere's top-level document shape" do
    request = Crig::Completion::Request::CompletionRequestBuilder
      .from_prompt("What is glarb-glarb?")
      .document(Crig::Completion::Request::Document.new(
        "doc_1",
        "Definition of glarb-glarb: an ancient tool.",
        {"source" => "field-notes"}
      ))
      .build

    payload = Crig::Providers::Cohere::CohereCompletionRequest
      .from_request(Crig::Providers::Cohere::COMMAND_A_03_2025, request)
      .to_json_value

    payload["documents"].as_a.should eq([JSON.parse(%({
      "id":"doc_1",
      "data":{"text":"Definition of glarb-glarb: an ancient tool.","source":"field-notes"}
    }))])
  end
end
