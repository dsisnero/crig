require "../../../spec_helper"
require "../../../support/responses_wire_fold"

# Upstream `providers/openai/responses_api/streaming/tests.rs`: a content part a
# chunk announces is whatever the provider sent. The wire reads it leniently, so
# a part rig does not model reaches the decoder as a no-op — the content arrives
# through its delta events — rather than failing the reply.
describe "OpenAI Responses content parts" do
  it "lets an unmodeled content part reach the decoder as a no-op" do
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
