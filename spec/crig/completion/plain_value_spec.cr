require "../../spec_helper"

# A completion response's plain-value accessors (ported from
# `completion/request/plain_value_tests.rs`, upstream
# `completion/request.rs`'s `CompletionResponse::{text, reasoning, tool_calls,
# message}` and the `reasoning_text` helper, #2600): the parts of a turn read
# back as the strings, calls and assistant message a caller wants, in the order
# the provider sent them, without the caller filtering `choice` itself.
private def plain_value_call(id : String, name : String) : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.tool_call(id, name, JSON.parse(%({"q":"#{id}"})))
end

private def plain_value_reasoning(
  reasoning : Crig::Completion::Reasoning,
) : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.new(
    Crig::Completion::AssistantContent::Kind::Reasoning,
    reasoning: reasoning,
  )
end

private def plain_value_response(
  choice : Array(Crig::Completion::AssistantContent),
  response_id : String? = nil,
) : Crig::Completion::CompletionResponse(JSON::Any)
  Crig::Completion::CompletionResponse(JSON::Any).new(
    choice,
    Crig::Completion::Usage.new,
    JSON::Any.new(nil),
    response_id: response_id,
  )
end

describe "a completion response's plain values (v0.43)" do
  it "concatenates the text parts in order" do
    response = plain_value_response([
      Crig::Completion::AssistantContent.text("Par"),
      Crig::Completion::AssistantContent.reasoning("not text"),
      plain_value_call("c1", "lookup"),
      Crig::Completion::AssistantContent.text("is"),
    ])

    response.text.should eq("Paris")
  end

  it "concatenates reasoning text and summaries in order, without encrypted or redacted parts" do
    response = plain_value_response([
      Crig::Completion::AssistantContent.reasoning("first, "),
      Crig::Completion::AssistantContent.text("answer"),
      plain_value_reasoning(Crig::Completion::Reasoning.new(["then ", "done"].join(""))),
      plain_value_reasoning(Crig::Completion::Reasoning.new("", redacted: true)),
      plain_value_reasoning(Crig::Completion::Reasoning.new("", redacted: true)),
    ])

    # Upstream joins with no separator and takes no text from encrypted or
    # redacted reasoning: only what the model actually said out loud.
    response.reasoning.should eq("first, then done")
    response.text.should eq("answer")
  end

  it "is the calls in order, skipping the text between them" do
    response = plain_value_response([
      plain_value_call("c1", "a"),
      Crig::Completion::AssistantContent.text("between"),
      plain_value_call("c2", "b"),
    ])

    response.tool_calls.map(&.function.name).should eq(["a", "b"])
  end

  it "is the assistant turn with the response's origin and stop" do
    choice = [
      Crig::Completion::AssistantContent.reasoning("hmm"),
      Crig::Completion::AssistantContent.text("hi"),
      plain_value_call("c1", "a"),
    ]
    response = plain_value_response(choice, response_id: "resp_1")

    message = response.message
    message.should_not be_nil
    message = message.not_nil!
    message.role.assistant?.should be_true
    message.origin.should eq(response.origin)
    message.stop.should eq(response.stop)
    # The turn carries the choice verbatim, in the same order.
    message.content.map(&.as(Crig::Completion::AssistantContent).kind).should eq(
      choice.map(&.kind)
    )
  end

  it "reads empty for an empty choice" do
    response = plain_value_response([] of Crig::Completion::AssistantContent)

    response.text.should eq("")
    response.reasoning.should eq("")
    response.tool_calls.should be_empty
    # An empty choice is no turn at all: there is nothing to append.
    response.message.should be_nil
  end
end
