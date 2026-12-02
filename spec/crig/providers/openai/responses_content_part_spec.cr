require "../../../spec_helper"
require "../../../support/responses_wire_fold"

# Upstream `providers/openai/responses_api/streaming/tests.rs`: a content part a
# chunk announces is a tagged shape. A known tag decodes; a known tag with a
# defective payload is a data-level defect (never a skippable unknown part); a
# non-string `type` is a defect too; a duplicated `type` key resolves on its last
# occurrence; and a tag rig does not model is preserved verbatim, so an
# unmodeled part is a no-op rather than a failed reply.
private def openai_content_part(value : JSON::Any) : Crig::Providers::OpenAI::ContentPartChunkPart
  Crig::Providers::OpenAI::ContentPartChunkPart.from_json_value(value)
end

describe Crig::Providers::OpenAI::ContentPartChunkPart do
  it "decodes a known tag" do
    part = openai_content_part(JSON.parse(%({"type":"output_text","text":"hi"})))

    part.kind.should eq(Crig::Providers::OpenAI::ContentPartChunkPart::Kind::OutputText)
    part.text.should eq("hi")
  end

  it "errors on a known tag with a defective payload" do
    [%({"type":"output_text","text":42}), %({"type":"summary_text","text":42})].each do |wire|
      expect_raises(Crig::ProviderError) do
        openai_content_part(JSON.parse(wire))
      end
    end
  end

  it "errors on a non-string type" do
    [%({"type":42,"text":"hi"}), %({"type":null,"text":"hi"})].each do |wire|
      expect_raises(Crig::ProviderError) do
        openai_content_part(JSON.parse(wire))
      end
    end
  end

  it "dispatches a duplicated type key on its last occurrence" do
    part = openai_content_part(JSON.parse(%({"type":"bogus","type":"output_text","text":"hi"})))

    part.kind.should eq(Crig::Providers::OpenAI::ContentPartChunkPart::Kind::OutputText)
    part.text.should eq("hi")
  end

  it "preserves an unmodeled tag verbatim" do
    wire = %({"type":"refusal","refusal":"no"})
    part = openai_content_part(JSON.parse(wire))

    part.kind.should eq(Crig::Providers::OpenAI::ContentPartChunkPart::Kind::Unknown)
    part.to_json_value.should eq(JSON.parse(wire))
  end

  it "lets an unmodeled content part reach the decoder as a no-op" do
    # A `response.content_part.added` frame naming a part rig does not model
    # must not fail the reply (the content arrives through its delta events).
    events = [
      JSON.parse(%({"type":"response.content_part.added","item_id":"msg_1","output_index":0,"content_index":0,"sequence_number":1,"part":{"type":"refusal","refusal":"no"}})),
      JSON.parse(%({"type":"response.output_text.delta","item_id":"msg_1","output_index":0,"content_index":0,"sequence_number":2,"delta":"hi"})),
      JSON.parse({"type" => "response.completed", "sequence_number" => 3, "response" => {
        "id" => "resp", "object" => "response", "created_at" => 1, "status" => "completed", "model" => "gpt-4o",
        "usage" => {"input_tokens" => 1, "output_tokens" => 1, "total_tokens" => 2},
        "output" => [] of JSON::Any, "tools" => [] of JSON::Any,
      }}.to_json),
    ]
    choices, _final = responses_wire_items(events)

    choices.any? { |choice| choice.event.try(&.event.text?) && choice.event.try(&.text) == "hi" }.should be_true
  end
end
