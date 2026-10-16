require "../../../spec_helper"

describe Crig::Providers::OpenAI::Chat::Message do
  it "drops an assistant turn containing only reasoning" do
    assistant = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.reasoning("hidden").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
      )
    )

    Crig::Providers::OpenAI::Chat::Message.from_core_message(assistant).should be_empty
  end

  it "attaches reasoning to a text and tool-call assistant message" do
    assistant = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
        Crig::Completion::AssistantContent.reasoning("hidden", Crig::Completion::Issuer.new("openai")).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        Crig::Completion::AssistantContent.text("visible").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        Crig::Completion::AssistantContent.tool_call("call_1", "subtract", JSON.parse(%({"x":2,"y":1}))).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
      ])
    )

    message = Crig::Providers::OpenAI::Chat::Message.from_core_message(assistant).first

    message.reasoning_content.should eq("hidden")
    message.tool_calls.first.id.should eq("call_1")
    message.to_json_value["reasoning_content"].as_s.should eq("hidden")
  end

  it "roundtrips assistant reasoning from an OpenAI wire message" do
    message = Crig::Providers::OpenAI::Chat::Message.from_json_value(JSON.parse(%({
      "role":"assistant","content":"visible","reasoning_content":"hidden"
    })))

    replayed = message.to_core_message
    replayed.content.to_a.compact_map { |entry| entry.as?(Crig::Completion::AssistantContent) }
      .select(&.kind.reasoning?).first.not_nil!.reasoning.not_nil!.display_text.should eq("hidden")
  end
end
