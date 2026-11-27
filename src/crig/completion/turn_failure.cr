module Crig::Completion
  # One failure rule for runtimes and replay (completion/message.rs).
  def self.turn_failure(choice : Enumerable(AssistantContent), stop : StopReason?, finish : FinishReason?) : String?
    failed = stop.try(&.failure?) ? stop : nil
    if failed && choice.any?(&.kind.tool_call?)
      return "the turn failed, so none of its tool calls ran: #{failed.reason}"
    end
    answered = !turn_delivered_no_answer(choice)
    if !answered && finish.try(&.truncated_output?)
      return finish.try(&.no_answer_message)
    end
    if failed.try(&.kind.error?)
      answered ? "the provider failed the turn: #{failed.try(&.reason)}" : "the provider failed the turn without an answer: #{failed.try(&.reason)}"
    end
  end
end
