require "../../../spec_helper"

describe "OpenAI Responses top-level reasoning" do
  it "normalizes a provider reasoning string before ordinary output" do
    response = Crig::Providers::OpenAI::CompletionResponsePayload.from_json(%({
      "id":"resp_123","object":"response","created_at":0,"status":"completed","model":"compatible-model",
      "reasoning":"thinking through the answer","output":[{
        "type":"message","id":"msg_123","status":"completed","role":"assistant",
        "content":[{"type":"output_text","annotations":[],"text":"done"}]
      }],"tools":[]
    }))

    response.provider_reasoning.should eq("thinking through the answer")
    response.reasoning_metadata.should be_nil
    response.to_json_value["reasoning"].as_s.should eq("thinking through the answer")

    choice = response.to_completion_response.choice
    choice.map(&.kind).should eq([
      Crig::Completion::AssistantContent::Kind::Reasoning,
      Crig::Completion::AssistantContent::Kind::Text,
    ])
    choice.first.reasoning.not_nil!.display_text.should eq("thinking through the answer")
  end

  it "accepts a reasoning-only response" do
    response = Crig::Providers::OpenAI::CompletionResponsePayload.from_json(%({
      "id":"resp_123","object":"response","created_at":0,"status":"completed","model":"compatible-model",
      "reasoning":"thinking only","output":[],"tools":[]
    }))

    choice = response.to_completion_response.choice
    choice.size.should eq(1)
    choice.first.kind.should eq(Crig::Completion::AssistantContent::Kind::Reasoning)
  end

  it "treats null response metadata as an empty map" do
    response = Crig::Providers::OpenAI::CompletionResponsePayload.from_json(%({
      "id":"resp_123","object":"response","created_at":0,"status":"completed","model":"compatible-model",
      "metadata":null,"output":[{
        "type":"message","id":"msg_123","status":"completed","role":"assistant",
        "content":[{"type":"output_text","annotations":[],"text":"done"}]
      }],"tools":[]
    }))

    Crig::Providers::OpenAI::AdditionalParameters
      .from_json_value(response.additional_parameters)
      .metadata
      .should be_empty
  end
end
