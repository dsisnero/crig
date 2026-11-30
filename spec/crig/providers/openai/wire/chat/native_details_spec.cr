require "../../../../../spec_helper"

# All five cases of the original reasoning_details history cell.
describe "Chat native reasoning details (v0.44 history_tests.rs)" do
  it "folds and replays details identically wherever they arrive" do
    helper = ChatNativeHistory
    dialect = Crig::Providers::OpenAI::Wire::Dialects::OPENROUTER
    wire = helper.wire(dialect, "anthropic/claude-opus-5.5")
    signature = JSON.parse(%q({"type":"reasoning.text","signature":"AY89a19Q","format":"google-gemini-v1","index":0}))
    signed = JSON.parse(%q({"type":"reasoning.text","text":"plan","signature":"EsYF","format":"anthropic-claude-v1","index":0}))
    encrypted = JSON.parse(%q({"type":"reasoning.encrypted","data":"enc","format":"openai-responses-v1","index":0,"id":"rs_1"}))
    call = JSON.parse(%q({"id":"call_1","type":"function","function":{"name":"f","arguments":"{}"}}))
    second = JSON.parse(%q({"id":"call_2","type":"function","function":{"name":"f","arguments":"{}"}}))
    streamed_call = JSON.parse(call.to_json)
    streamed_call.as_h["index"] = JSON::Any.new(0_i64)
    streamed_second = JSON.parse(second.to_json)
    streamed_second.as_h["index"] = JSON::Any.new(1_i64)
    signs_call = JSON.parse(%q({"type":"reasoning.encrypted","data":"gsig","format":"google-gemini-v1","index":0,"id":"call_1"}))
    cases = [
      {JSON.parse({"role" => "assistant", "content" => "The code is amber.", "reasoning_details" => [signature]}.to_json), [JSON.parse(%q({"role":"assistant","content":"The code is amber."})), JSON.parse({"role" => "assistant", "content" => "", "reasoning_details" => [signature]}.to_json)], %w[Reasoning Text]},
      {JSON.parse({"role" => "assistant", "content" => "answer", "reasoning" => "plan", "reasoning_details" => [signed, encrypted]}.to_json), [JSON.parse({"role" => "assistant", "reasoning" => "plan", "reasoning_details" => [signed]}.to_json), JSON.parse(%q({"content":"answer"})), JSON.parse({"reasoning_details" => [encrypted]}.to_json)], %w[Reasoning Text]},
      {JSON.parse(%q({"role":"assistant","content":"ab","reasoning":"xy"})), [JSON.parse(%q({"role":"assistant","reasoning":"x"})), JSON.parse(%q({"content":"a"})), JSON.parse(%q({"reasoning":"y"})), JSON.parse(%q({"content":"b"}))], %w[Reasoning Text]},
      {JSON.parse({"role" => "assistant", "reasoning_details" => [encrypted], "tool_calls" => [call]}.to_json), [JSON.parse({"role" => "assistant", "reasoning_details" => [encrypted]}.to_json), JSON.parse({"tool_calls" => [streamed_call]}.to_json)], %w[Reasoning ToolCall]},
      {JSON.parse({"role" => "assistant", "content" => "Checking.", "tool_calls" => [call, second], "reasoning_details" => [signs_call]}.to_json), [JSON.parse(%q({"role":"assistant","content":"Checking."})), JSON.parse({"tool_calls" => [streamed_call], "reasoning_details" => [signs_call]}.to_json), JSON.parse({"tool_calls" => [streamed_second]}.to_json)], %w[Reasoning Text ToolCall ToolCall]},
    ]
    cases.each do |(message, deltas, kinds)|
      finish = message.as_h.has_key?("tool_calls") ? "tool_calls" : "stop"
      unary = helper.decode(wire, [helper.whole(message, finish)])
      frames = deltas.map { |delta| helper.chunk(delta) } + [helper.chunk(JSON.parse("{}"), finish), "[DONE]"]
      streamed = helper.decode(wire, frames, true)
      unary.choice.should eq(streamed.choice)
      streamed.choice.map(&.kind.to_s).should eq(kinds)
      replayed = helper.sent(wire, [Crig::Completion::Message.user("q"), helper.turn(streamed)])
      helper.sent(wire, [Crig::Completion::Message.user("q"), helper.turn(unary)]).should eq(replayed)
      %w[reasoning reasoning_details].each { |key| replayed["messages"][1][key]?.should eq(message[key]?) }
    end
  end
end
