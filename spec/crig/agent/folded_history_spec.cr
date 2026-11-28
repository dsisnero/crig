require "../../spec_helper"

private alias FC = Crig::Completion

describe "agent history from the folded response" do
  it "preserves the fold's origin and stop in accepted history" do
    origin = FC::Origin.new("mock.api", "mock", "requested")
    origin.response_id = "reply"
    response = FC::CompletionResponse(JSON::Any).new([FC::AssistantContent.text("answer")], FC::Usage.new, JSON::Any.new(nil), origin: origin)
    run = Crig::AgentRun.new(FC::Message.user("hi"))
    run.next_step.call_model?.should be_true
    run.model_response(Crig::ModelTurn.new(choice: response.choice, response_metadata: response.metadata))
    run.next_step.done?.should be_true
    run.messages.last.origin.should eq(origin)
    run.messages.last.stop.should eq(FC::StopReason.stop)
  end

  it "runs calls with unknown finish reasons only when explicitly accepted" do
    [false, true].each do |accept|
      content = FC::AssistantContent.tool_call("call", "lookup", JSON.parse("{}"))
      response = FC::CompletionResponse(JSON::Any).new([content], FC::Usage.new, JSON::Any.new(nil), finish_reason: FC::FinishReason.from_wire("weird")).accept_unknown_finish_reasons(accept)
      run = Crig::AgentRun.new(FC::Message.user("hi"))
      run.next_step.call_model?.should be_true
      turn = Crig::ModelTurn.new(choice: response.choice, allowed_tools: ["lookup"], response_metadata: response.metadata)
      if accept
        run.model_response(turn)
        run.next_step.call_tools?.should be_true
        run.messages.last.stop.should eq(FC::StopReason.tool_use)
      else
        expect_raises(FC::PromptError, /none of its tool calls ran/) { run.model_response(turn) }
      end
    end
  end

  it "rejects failed text and tool turns before accepting history or executing calls" do
    [false, true].each do |calls|
      content = calls ? FC::AssistantContent.tool_call("call", "lookup", JSON.parse("{}")) : FC::AssistantContent.text("partial")
      response = FC::CompletionResponse(JSON::Any).new([content], FC::Usage.new, JSON::Any.new(nil), error: "refused")
      run = Crig::AgentRun.new(FC::Message.user("hi"))
      run.next_step.call_model?.should be_true
      expect_raises(FC::PromptError, /refused/) do
        run.model_response(Crig::ModelTurn.new(choice: response.choice, allowed_tools: ["lookup"], response_metadata: response.metadata))
      end
      run.messages.should eq([FC::Message.user("hi")])
    end
  end
end
