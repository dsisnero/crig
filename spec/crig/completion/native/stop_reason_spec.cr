require "../../../spec_helper"

describe Crig::Completion::StopReason do
  it "round trips the complete non-exhaustive vocabulary" do
    reasons = [Crig::Completion::StopReason.stop, Crig::Completion::StopReason.length, Crig::Completion::StopReason.tool_use, Crig::Completion::StopReason.error("failed"), Crig::Completion::StopReason.aborted("cancelled")]
    reasons.map(&.kind.to_s).sort.should eq(["Aborted", "Error", "Length", "Stop", "ToolUse"])
    reasons.map(&.to_json).should eq([%("stop"), %("length"), %("tool_use"), %({"error":"failed"}), %({"aborted":"cancelled"})])
    reasons.each { |reason| Crig::Completion::StopReason.from_json(reason.to_json).should eq(reason) }
    reasons.map(&.failure?).should eq([false, false, false, true, true])
  end

  it "fails answered provider errors and calls on any failed turn" do
    answered = [Crig::Completion::AssistantContent.text("hi")]
    failed = Crig::Completion::StopReason.error("refused")
    Crig::Completion.turn_failure(answered, failed, nil).should eq("the provider failed the turn: refused")
    filtered = Crig::Completion::StopReason.error("Provider finish_reason: content_filter")
    Crig::Completion.turn_failure(answered, filtered, Crig::Completion::FinishReason.from_wire("content_filter")).should eq("the provider failed the turn: Provider finish_reason: content_filter")
    Crig::Completion.turn_failure(answered, Crig::Completion::StopReason.aborted("cancelled"), nil).should be_nil
    call = Crig::Completion::AssistantContent.tool_call("call_1", "lookup", JSON.parse("{}"))
    [failed, Crig::Completion::StopReason.aborted("cancelled")].each do |stop|
      Crig::Completion.turn_failure(answered + [call], stop, nil).should eq("the turn failed, so none of its tool calls ran: #{stop.reason}")
    end
  end

  it "fails answerless truncation and keeps completed calls at the length limit" do
    empty = [Crig::Completion::AssistantContent.reasoning("thinking")]
    finish = Crig::Completion::FinishReason.from_wire("length")
    Crig::Completion.turn_failure(empty, Crig::Completion::StopReason.length, finish).should eq(finish.no_answer_message)
    Crig::Completion.turn_failure(empty, Crig::Completion::StopReason.error("refused"), nil).should eq("the provider failed the turn without an answer: refused")
    Crig::Completion.turn_failure(empty, Crig::Completion::StopReason.stop, Crig::Completion::FinishReason.from_wire("stop")).should be_nil
    call = Crig::Completion::AssistantContent.tool_call("call_1", "lookup", JSON.parse("{}"))
    Crig::Completion.turn_failure([call], Crig::Completion::StopReason.length, finish).should be_nil
    Crig::Completion.turn_failure([call], Crig::Completion::StopReason.tool_use, Crig::Completion::FinishReason.from_wire("tool_calls")).should be_nil
    Crig::Completion.turn_failure([Crig::Completion::AssistantContent.text("hi")], Crig::Completion::StopReason.length, finish).should be_nil
  end
end
