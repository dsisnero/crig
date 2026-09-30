require "../../../spec_helper"

describe "OpenRouter assistant replay" do
  it "does not serialize response images back into request messages" do
    message = Crig::Providers::OpenRouter::Message.new(
      Crig::Providers::OpenRouter::Message::Kind::Assistant,
      assistant_content: [Crig::Providers::OpenAI::Chat::AssistantContent.text("Hello")],
      images: [Crig::Providers::OpenRouter::ResponseImage.new("data:image/png;base64,abc")],
    )

    serialized = message.to_json_value
    serialized["images"]?.should be_nil
    serialized["content"].as_s.should eq("Hello")
  end

  it "encodes text, summary, encrypted, and redacted reasoning as OpenRouter details" do
    reasoning = Crig::Completion::Reasoning.new([
      Crig::Completion::ReasoningContent.text("step", "sig_step"),
      Crig::Completion::ReasoningContent.summary("summary"),
      Crig::Completion::ReasoningContent.encrypted("enc_blob"),
      Crig::Completion::ReasoningContent.redacted("redacted_blob"),
    ], "rs_2")
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.new(Crig::Completion::AssistantContent::Kind::Reasoning, reasoning: reasoning)
      ),
    )

    replay = Crig::Providers::OpenRouter::Message.from_core_message(message).first
    details = replay.reasoning_details
    details.map(&.kind).should eq([
      Crig::Providers::OpenRouter::ReasoningDetails::Kind::Text,
      Crig::Providers::OpenRouter::ReasoningDetails::Kind::Summary,
      Crig::Providers::OpenRouter::ReasoningDetails::Kind::Encrypted,
      Crig::Providers::OpenRouter::ReasoningDetails::Kind::Encrypted,
    ])
    details.first.text.should eq("step")
    details.first.signature.should eq("sig_step")
    details[1].summary.should eq("summary")
    details[2].data.should eq("enc_blob")
    details[3].data.should eq("redacted_blob")
  end
end
