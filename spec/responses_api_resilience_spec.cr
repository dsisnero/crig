require "./spec_helper"

describe "OpenAI Responses API resilience fixes" do
  it "tolerates reasoning with no provider item to replay" do
    reasoning = Crig::Completion::Reasoning.new("let me think")
    Crig::Providers::OpenAI::OpenAIReasoning.from_core(reasoning).should be_nil
    Crig::Providers::OpenAI::OpenAIReasoning.from_core(reasoning, JSON.parse(%({"type":"reasoning","summary":[]}))).should be_nil
  end

  it "tolerates a hand-built assistant message with no response id" do
    msg = Crig::Completion::Message.assistant("response")
    items = Crig::Providers::OpenAI::InputItem.from_completion_message(msg)
    items.should_not be_empty
    items.first.to_json_value["id"]?.should be_nil
  end
end
