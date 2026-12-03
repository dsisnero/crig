require "../../../support/anthropic_native"

describe "native Messages terminals" do
  it "preserves empty legal terminals without fabricating text" do
    {"end_turn"      => Crig::Completion::FinishReason::Kind::Stop,
     "stop_sequence" => Crig::Completion::FinishReason::Kind::Stop,
     "max_tokens"    => Crig::Completion::FinishReason::Kind::Length,
     "tool_use"      => Crig::Completion::FinishReason::Kind::ToolCalls,
     "refusal"       => Crig::Completion::FinishReason::Kind::ContentFilter}.each do |reason, kind|
      # The pinned native decoder reports the terminal even without content;
      # the retired typed parser imposed an extra non-end_turn rejection.
      [[] of JSON::Any, [JSON.parse(%({"type":"text","text":"done"}))]].each do |content|
        response = AnthropicNative.decode(content, reason)
        response.choice.size.should eq(content.size)
        response.finish_reason.not_nil!.kind.should eq(kind)
      end
    end
  end
end
