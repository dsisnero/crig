require "../../spec_helper"

describe Crig::Completion::Message do
  it "exposes the system helper with System role" do
    message = Crig::Completion::Message.system("You are concise.")

    message.role.system?.should be_true
    message.rag_text.should eq("You are concise.")
  end
end
describe Crig::Completion::Message, tags: %w[completion message] do
  it "builds a user message" do
    message = Crig::Completion::Message.user("hello")

    message.role.user?.should be_true
    message.rag_text.should eq("hello")
  end

  it "stores an assistant turn with its origin and stop, never a message id" do
    turn = Crig::Completion::AssistantMessage.new(
      [Crig::Completion::AssistantContent.text("hi")],
      Crig::Completion::Origin.new("openai.chat", "openai", "gpt-4o"),
      Crig::Completion::StopReason.stop,
    )
    message = Crig::Completion::Message.assistant(turn)

    message.role.assistant?.should be_true
    message.origin.not_nil!.provider.should eq("openai")
    message.stop.not_nil!.kind.stop?.should be_true
    JSON.parse(message.to_json).as_h.keys.sort.should eq(%w[content origin role stop])
  end

  it "builds a tool result message answering one call" do
    call = Crig::Completion::CallId.from_wire("call-1")
    message = Crig::Completion::Message.tool_result(call, "lookup", "done")
    content = message.content.first.as(Crig::Completion::UserContent)
    tool_result = content.tool_result
    tool_result.should_not be_nil
    text = tool_result.as(Crig::Completion::ToolResult).content.first.text
    text.should_not be_nil

    content.kind.tool_result?.should be_true
    tool_result.as(Crig::Completion::ToolResult).call.should eq(call)
    text.as(Crig::Completion::Text).text.should eq("done")
  end
end
