require "../../../../spec_helper"
require "../../../../support/responses_wire_fold"

# Ported from `providers/openai/responses_api/tests.rs` (v0.44.0): the reply's
# `raw` is the provider's body exactly as it arrived — a field the normalized
# response lacks stays in the capture — and folding that capture again, with the
# transport's header id reattached, reproduces every normalized field. The
# transport id is not part of the capture.
private RS_REQUEST_ID = "req_unit_responses_0001"

# A Responses body carrying `service_tier`, which the normalized response lacks.
private RS_BODY = <<-JSON
  {
    "id": "resp_raw_1",
    "object": "response",
    "created_at": 1700000000,
    "status": "completed",
    "error": null,
    "incomplete_details": null,
    "instructions": null,
    "max_output_tokens": null,
    "model": "gpt-4o-mini-2024-07-18",
    "service_tier": "default",
    "usage": {
      "input_tokens": 4,
      "input_tokens_details": {"cached_tokens": 0},
      "output_tokens": 3,
      "output_tokens_details": {"reasoning_tokens": 0},
      "total_tokens": 7
    },
    "output": [{
      "type": "message",
      "id": "msg_raw_1",
      "role": "assistant",
      "status": "completed",
      "content": [{"type": "output_text", "text": "hello", "annotations": []}]
    }],
    "tools": []
  }
  JSON

describe Crig::Providers::OpenAI::Responses do
  it "captures the provider body as its raw" do
    wire = Crig::Providers::OpenAI::OpenAIConfig.new("test-key").responses("gpt-4o-mini")
    body = JSON.parse(RS_BODY)
    response = Crig::Driver::Model.new(
      wire,
      WireSpecLocalTransport.new(
        [Crig::HttpClient::WireFrame.text(RS_BODY)],
        request_id: RS_REQUEST_ID,
        document: body,
      ),
    ).call(responses_wire_request("hello"))

    raw = response.raw
    raw.should eq(body)
    raw["service_tier"].as_s.should eq("default")
    raw["provider_request_id"]?.should be_nil

    refolded = responses_wire_fold([raw], model: "gpt-4o-mini")
    # The capture is body only: the header id stays with the transport, so the
    # re-fold has none and the response's identity carries it.
    refolded.provider_request_id.should be_nil
    refolded.identity.response_id.should eq(response.identity.response_id)
    response.identity.provider_request_id.should eq(RS_REQUEST_ID)
    # Every other normalized field the capture carries agrees.
    refolded.finish_reason.should eq(response.finish_reason)
    refolded.model.should eq(response.model)
    refolded.choice.should eq(response.choice)
    # The catalog prices gpt-4o-mini, and each fold prices its own request model.
    response.usage.cost.should_not be_nil
    refolded.usage.cost.should eq(response.usage.cost)
    response.provider_request_id.should eq(RS_REQUEST_ID)
  end
end
