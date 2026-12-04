require "./spec_helper"

describe "OpenAI Responses API resilience fixes" do
  it "tolerates a hand-built assistant message with no response id" do
    msg = Crig::Completion::Message.assistant("response")
    items = responses_input_items([msg])
    items.should_not be_empty
    # A message with no stored origin still travels: its text is the answer, and
    # the id is one the request itself issued.
    items.first["content"].as_a.first["text"].as_s.should eq("response")
    items.first["id"].as_s.should start_with("msg_rig_")
  end
end
