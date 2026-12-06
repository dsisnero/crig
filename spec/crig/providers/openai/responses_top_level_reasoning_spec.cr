require "../../../spec_helper"

private def top_level_reasoning_response(document : String) : Crig::Completion::CompletionResponse(JSON::Any)
  wire = Crig::Providers::OpenAI::OpenAIConfig
    .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "key")
    .responses("compatible-model")
  request = Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("hi")],
  )
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  Crig::Providers::OpenAI.decode_terminal_response(wire, prepared, JSON.parse(document))
end

describe "OpenAI Responses top-level reasoning" do
  it "normalizes a provider reasoning string before ordinary output" do
    raw = %({
      "id":"resp_123","object":"response","created_at":0,"status":"completed","model":"compatible-model",
      "reasoning":"thinking through the answer","output":[{
        "type":"message","id":"msg_123","status":"completed","role":"assistant",
        "content":[{"type":"output_text","annotations":[],"text":"done"}]
      }],"tools":[]
    })

    response = top_level_reasoning_response(raw)

    # A top-level `reasoning` string is the provider's own field: it stays in the
    # reply's document and leads the turn as canonical reasoning text.
    response.raw.should eq(JSON.parse(raw))
    response.choice.map(&.kind).should eq([
      Crig::Completion::AssistantContent::Kind::Reasoning,
      Crig::Completion::AssistantContent::Kind::Text,
    ])
    response.choice.first.reasoning.not_nil!.text.should eq("thinking through the answer")
    response.text.should eq("done")
  end

  it "accepts a reasoning-only response" do
    response = top_level_reasoning_response(%({
      "id":"resp_123","object":"response","created_at":0,"status":"completed","model":"compatible-model",
      "reasoning":"thinking only","output":[],"tools":[]
    }))

    response.choice.size.should eq(1)
    response.choice.first.kind.should eq(Crig::Completion::AssistantContent::Kind::Reasoning)
    # The turn delivered no answer; the runtime is what refuses to take it as a
    # completion.
    Crig::Completion.turn_delivered_no_answer(response.choice).should be_true
  end

  it "accepts a reply whose metadata is null" do
    response = top_level_reasoning_response(%({
      "id":"resp_123","object":"response","created_at":0,"status":"completed","model":"compatible-model",
      "metadata":null,"output":[{
        "type":"message","id":"msg_123","status":"completed","role":"assistant",
        "content":[{"type":"output_text","annotations":[],"text":"done"}]
      }],"tools":[]
    }))

    # The null is the provider's own value, and the reply folds like any other.
    response.raw["metadata"].raw.should be_nil
    response.text.should eq("done")
  end
end
