require "../../../support/anthropic_native"

describe "native code execution results" do
  it "retains ordinary, encrypted and structured results as opaque blocks" do
    [JSON.parse(%({"type":"code_execution_tool_result","tool_use_id":"ce_1","content":[{"type":"text","text":"result: 42"}]})),
     JSON.parse(%({"type":"code_execution_tool_result","tool_use_id":"ce_2","content":[{"type":"text","text":"Execution completed"},{"type":"encrypted_code_execution_result","data":"encrypted-data"}]})),
     JSON.parse(%({"type":"code_execution_tool_result","tool_use_id":"ce_3","content":[{"type":"text","text":"done"}]}))].each do |item|
      response = AnthropicNative.decode([item])
      block = response.choice.first
      block.kind.opaque?.should be_true
      block.opaque.not_nil!.item.should eq(item)
      restored = Crig::Completion::Message.from_json(response.message.not_nil!.to_json)
      restored.assistant_turn.not_nil!.content.first.opaque.not_nil!.item.should eq(item)
    end
  end
end
