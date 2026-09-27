require "../../../spec_helper"

module Crig::Providers::Anthropic
  describe CompletionResponse do
    it "accepts empty end-turn and named stop-sequence responses without fabricating text" do
      empty_response = ->(reason : String, sequence : String?) do
        CompletionResponse.new([] of Content, "msg_123", CLAUDE_3_5_SONNET, "assistant", Usage.new(7_i64, 2_i64), reason, sequence)
      end
      end_turn = empty_response.call("end_turn", nil)
      end_turn.to_crig_response.choice.should be_empty
      end_turn.to_crig_response.finish_reason.not_nil!.kind.stop?.should be_true

      stopped = empty_response.call("stop_sequence", "alpha")
      stopped.to_crig_response.choice.should be_empty
      stopped.to_crig_response.finish_reason.not_nil!.kind.stop?.should be_true
    end

    it "rejects empty responses outside Anthropic's legal terminals" do
      empty_response = ->(reason : String) do
        CompletionResponse.new([] of Content, "msg_123", CLAUDE_3_5_SONNET, "assistant", Usage.new(7_i64, 2_i64), reason)
      end
      {"tool_use", "max_tokens", "refusal", "pause_turn", "stop_sequence"}.each do |reason|
        expect_raises(Crig::Completion::CompletionError, "Response contained no message or tool call (empty)") do
          empty_response.call(reason).to_crig_response
        end
      end
    end

    it "maps Anthropic terminal reasons onto the normalized vocabulary" do
      {"end_turn"      => Crig::Completion::FinishReason::Kind::Stop,
       "stop_sequence" => Crig::Completion::FinishReason::Kind::Stop,
       "max_tokens"    => Crig::Completion::FinishReason::Kind::Length,
       "tool_use"      => Crig::Completion::FinishReason::Kind::ToolCalls,
       "refusal"       => Crig::Completion::FinishReason::Kind::ContentFilter}.each do |reason, kind|
        response = CompletionResponse.new([Content.text("done")], "msg_123", CLAUDE_3_5_SONNET, "assistant", Usage.new(7_i64, 2_i64), reason)
        response.to_crig_response.finish_reason.not_nil!.kind.should eq(kind)
      end
    end
  end
end
