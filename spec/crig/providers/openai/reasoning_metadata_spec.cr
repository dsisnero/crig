require "../../../spec_helper"

module Crig::Providers::OpenAI
  describe "Responses API reasoning metadata" do
    it "exposes object-shaped reasoning metadata" do
      json = JSON.parse(%({
        "id": "resp_1",
        "object": "response",
        "created_at": 0,
        "status": "completed",
        "model": "gpt-5.6",
        "output": [],
        "tools": [],
        "reasoning": {"effort": "low", "summary": [{"type": "summary_text", "text": "step 1"}]}
      }))
      payload = CompletionResponsePayload.from_json(json.to_json)
      metadata = payload.reasoning_metadata
      metadata.should be_truthy
      metadata.not_nil!["effort"].as_s.should eq("low")
    end

    it "exposes string-shaped reasoning" do
      json = JSON.parse(%({
        "id": "resp_1",
        "object": "response",
        "created_at": 0,
        "status": "completed",
        "model": "gpt-5.6",
        "output": [],
        "tools": [],
        "reasoning": "step by step reasoning"
      }))
      payload = CompletionResponsePayload.from_json(json.to_json)
      payload.reasoning_metadata.should be_nil
      payload.provider_reasoning.should eq("step by step reasoning")
    end

    it "returns nil when reasoning field is absent" do
      json = JSON.parse(%({
        "id": "resp_1",
        "object": "response",
        "created_at": 0,
        "status": "completed",
        "model": "gpt-5.6",
        "output": [],
        "tools": []
      }))
      payload = CompletionResponsePayload.from_json(json.to_json)
      payload.reasoning_metadata.should be_nil
    end

    it "retains future object-shaped reasoning metadata without making it assistant text" do
      metadata = %({"context":"future_context","effort":"ultra","summary":null,"future_control":{"depth":3}})
      payload = CompletionResponsePayload.from_json(%({
        "id":"resp_1","object":"response","created_at":0,"status":"completed","model":"future-model",
        "reasoning":#{metadata},"output":[{"type":"message","id":"msg_1","status":"completed","role":"assistant",
          "content":[{"type":"output_text","annotations":[],"text":"done"}]}],"tools":[]
      }))

      payload.reasoning_metadata.not_nil!.to_json.should eq(metadata)
      payload.provider_reasoning.should be_nil
      payload.to_json_value["reasoning"].to_json.should eq(metadata)
      payload.to_completion_response.choice.map(&.kind).should eq([Crig::Completion::AssistantContent::Kind::Text])
    end

    it "drops unsupported top-level reasoning shapes on response serialization" do
      {"null", "[\"unexpected\"]", "42", "true"}.each do |reasoning|
        payload = CompletionResponsePayload.from_json(%({
          "id":"resp_1","object":"response","created_at":0,"status":"completed","model":"compatible-model",
          "reasoning":#{reasoning},"output":[],"tools":[]
        }))

        payload.provider_reasoning.should be_nil
        payload.reasoning_metadata.should be_nil
        payload.to_json_value.as_h.has_key?("reasoning").should be_false
      end
    end

    it "does not duplicate a provider reasoning string when structured reasoning is present" do
      payload = CompletionResponsePayload.from_json(%({
        "id":"resp_1","object":"response","created_at":0,"status":"completed","model":"gpt-5.4",
        "reasoning":"provider top-level text","output":[
          {"type":"reasoning","id":"rs_123","summary":[{"type":"summary_text","text":"structured summary"}]},
          {"type":"message","id":"msg_1","status":"completed","role":"assistant",
           "content":[{"type":"output_text","annotations":[],"text":"done"}]}
        ],"tools":[]
      }))

      payload.to_completion_response.choice.count(&.kind.reasoning?).should eq(1)
    end
  end
end
