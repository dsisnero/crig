require "../../spec_helper"

# Whether a turn delivered an answer, and the diagnostic a truncating finish
# reason states for one that did not (upstream `message::turn_delivered_no_answer`
# and `FinishReason::no_answer_message`, #2538). A turn the provider cut short
# may legitimately be empty — the caller still has to learn why.
describe "Crig::Completion.turn_delivered_no_answer" do
  it "counts real text as an answer" do
    Crig::Completion.turn_delivered_no_answer(
      [Crig::Completion::AssistantContent.text("pong")]
    ).should be_false
  end

  it "does not count an empty text block" do
    Crig::Completion.turn_delivered_no_answer(
      [Crig::Completion::AssistantContent.text("")]
    ).should be_true
  end

  it "counts a tool call" do
    Crig::Completion.turn_delivered_no_answer(
      [Crig::Completion::AssistantContent.tool_call("call-1", "ping", JSON.parse("{}"))]
    ).should be_false
  end

  it "counts an image" do
    Crig::Completion.turn_delivered_no_answer(
      [Crig::Completion::AssistantContent.image_base64("aW1n")]
    ).should be_false
  end

  it "does not count reasoning, which is scratch work rather than an answer" do
    Crig::Completion.turn_delivered_no_answer(
      [Crig::Completion::AssistantContent.reasoning("let me think")]
    ).should be_true
  end

  it "counts an answer beside reasoning" do
    Crig::Completion.turn_delivered_no_answer(
      [
        Crig::Completion::AssistantContent.reasoning("let me think"),
        Crig::Completion::AssistantContent.text("the answer"),
      ]
    ).should be_false
  end
end

describe "Crig::Completion::FinishReason#no_answer_message" do
  it "names the output budget for a length cut" do
    message = Crig::Completion::FinishReason.new(
      Crig::Completion::FinishReason::Kind::Length
    ).no_answer_message

    message.should contain("finish_reason=Length")
    message.should contain("max_tokens")
  end

  it "names the content filter for a filtered turn" do
    message = Crig::Completion::FinishReason.new(
      Crig::Completion::FinishReason::Kind::ContentFilter
    ).no_answer_message

    message.should contain("finish_reason=ContentFilter")
    message.should contain("filtered")
  end

  it "explains any other reason without blaming the budget" do
    message = Crig::Completion::FinishReason.new(
      Crig::Completion::FinishReason::Kind::Stop
    ).no_answer_message

    message.should contain("finish_reason=Stop")
    message.should contain("ended before producing one")
  end
end
