require "../../spec_helper"

private def empty_request_message(role : Crig::Completion::Message::Role) : Crig::Completion::Message
  Crig::Completion::Message.new(
    role,
    [] of (Crig::Completion::UserContent | Crig::Completion::AssistantContent),
  )
end

private def empty_request(messages : Array(Crig::Completion::Message)) : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(messages)
end

private class RecordingCompletionModel
  getter calls : Int32 = 0

  def completion(request : Crig::Completion::Request::CompletionRequest)
    @calls += 1
    raise "the request must be rejected before the model is called"
  end
end

describe "CompletionRequest#validate_message_content (upstream #2640)" do
  it "rejects an empty chat history at the request boundary" do
    request = empty_request([] of Crig::Completion::Message)
    error = expect_raises(Crig::Completion::CompletionError) { request.validate_message_content }
    error.message.not_nil!.should contain("request has an empty chat history; providers require at least one message")
    error.kind.request_error?.should be_true
  end

  it "rejects an empty user message by role and index" do
    request = empty_request([empty_request_message(Crig::Completion::Message::Role::User)])
    error = expect_raises(Crig::Completion::CompletionError) { request.validate_message_content }
    error.message.not_nil!.should contain("user message at index 0 has no content")
  end

  it "rejects an empty assistant message by role and index" do
    request = empty_request([empty_request_message(Crig::Completion::Message::Role::Assistant)])
    error = expect_raises(Crig::Completion::CompletionError) { request.validate_message_content }
    error.message.not_nil!.should contain("assistant message at index 0 has no content")
  end

  it "rejects a tool result with no content blocks, naming its position" do
    tool_result = Crig::Completion::ToolResult.new("call_1", "lookup", [] of Crig::Completion::ToolResultContent)
    content = Crig::Completion::UserContent.new(Crig::Completion::UserContent::Kind::ToolResult, tool_result: tool_result)
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      [content.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
    )

    error = expect_raises(Crig::Completion::CompletionError) { empty_request([message]).validate_message_content }
    error.message.not_nil!.should contain("tool result for `lookup` at index 0 of the user message at index 0 has no content")
  end

  it "accepts a tool result holding one empty text block" do
    tool_result = Crig::Completion::ToolResult.new(
      "call_1",
      "lookup",
      [Crig::Completion::ToolResultContent.text("")],
    )
    content = Crig::Completion::UserContent.new(Crig::Completion::UserContent::Kind::ToolResult, tool_result: tool_result)
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      [content.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
    )

    empty_request([message]).validate_message_content
  end

  it "does not check a system message with empty content" do
    request = empty_request([Crig::Completion::Message.system("")])
    request.validate_message_content
  end

  it "allows construction and rejects only when a model send is attempted" do
    request = empty_request([] of Crig::Completion::Message)
    request.chat_history.should be_empty

    model = RecordingCompletionModel.new
    builder = Crig::Completion::Request::CompletionRequestBuilder.new(
      empty_request_message(Crig::Completion::Message::Role::User),
    )
    expect_raises(Crig::Completion::CompletionError) { builder.send(model) }
    model.calls.should eq(0)
  end
end
