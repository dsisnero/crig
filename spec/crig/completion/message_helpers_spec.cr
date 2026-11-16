require "../../spec_helper"

# The message helpers upstream exposes beside the message types (upstream
# `completion/message.rs`'s `ordered_assistant_content`, `canonical_streamed_choice`
# and `Message::tool_results`, #2578, #2617): a writer's parts are assembled in
# one order, a streamed choice is regrouped the same way, and a user turn of
# tool results is one message.
private def helper_reasoning(text : String) : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.reasoning(text, Crig::Completion::Issuer.new("test"))
end

private def helper_text(text : String) : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.text(text)
end

private def helper_call(id : String) : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.tool_call(id, "lookup", JSON.parse("{}"))
end

private def helper_result(id : String, text : String) : Crig::Completion::ToolResult
  Crig::Completion::ToolResult.new(
    id,
    "lookup",
    [Crig::Completion::ToolResultContent.text(text)],
  )
end

private def helper_kinds(
  choice : Array(Crig::Completion::AssistantContent),
) : Array(Crig::Completion::AssistantContent::Kind)
  choice.map(&.kind)
end

describe "the message helpers (v0.43)" do
  it "assembles assistant content as reasoning, then text, then the rest" do
    assembled = Crig::Completion::Message.ordered_assistant_content(
      [helper_reasoning("think")],
      [helper_text("answer")],
      [helper_call("c1")],
    )

    helper_kinds(assembled).should eq([
      Crig::Completion::AssistantContent::Kind::Reasoning,
      Crig::Completion::AssistantContent::Kind::Text,
      Crig::Completion::AssistantContent::Kind::ToolCall,
    ])
    assembled.first.reasoning.not_nil!.content.first.text.should eq("think")
  end

  it "regroups an interleaved streamed choice as reasoning, text, calls, then images" do
    interleaved = [
      helper_text("one"),
      helper_call("c1"),
      helper_reasoning("think"),
      Crig::Completion::AssistantContent.image_base64("Zm9v"),
      helper_text("two"),
      helper_call("c2"),
    ]

    regrouped = Crig::Completion::Message.canonical_streamed_choice(interleaved)

    helper_kinds(regrouped).should eq([
      Crig::Completion::AssistantContent::Kind::Reasoning,
      Crig::Completion::AssistantContent::Kind::Text,
      Crig::Completion::AssistantContent::Kind::Text,
      Crig::Completion::AssistantContent::Kind::ToolCall,
      Crig::Completion::AssistantContent::Kind::ToolCall,
      Crig::Completion::AssistantContent::Kind::Image,
    ])
    # Order within each group is the stream's own.
    regrouped[1].text.not_nil!.text.should eq("one")
    regrouped[2].text.not_nil!.text.should eq("two")
    regrouped[3].tool_call.not_nil!.id.should eq("c1")
    regrouped[4].tool_call.not_nil!.id.should eq("c2")
  end

  it "leaves a choice with no reasoning or calls in the order the stream sent it" do
    plain = [
      helper_text("one"),
      Crig::Completion::AssistantContent.image_base64("Zm9v"),
      helper_text("two"),
    ]

    Crig::Completion::Message.canonical_streamed_choice(plain).should eq(plain)
  end

  it "builds one user turn from tool results, in order" do
    message = Crig::Completion::Message.tool_results([
      helper_result("call_1", "first"),
      helper_result("call_2", "second"),
    ])

    message.role.user?.should be_true
    message.content.size.should eq(2)
    # Each result is a tool-result part of the same message, answered under its
    # own call id.
    message.content.map { |part| part.as(Crig::Completion::UserContent).tool_result.not_nil!.wire_call_id }
      .should eq(["call_1", "call_2"])
  end
end
