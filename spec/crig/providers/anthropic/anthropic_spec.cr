require "../../../support/anthropic_native"

describe "native Anthropic tool input" do
  it "keeps object, string, null and non-object calls with diagnostics" do
    [JSON.parse(%({"q":"rust","n":3})), JSON::Any.new(%({"q":"rust"})), JSON.parse(%("not json")), JSON.parse("null"), JSON.parse("[1,2,3]")].each do |input|
      item = JSON.parse(%({"type":"tool_use","id":"toolu_1","name":"lookup"})).as_h
      item["input"] = input
      response = AnthropicNative.decode([JSON::Any.new(item)], "tool_use")
      response.choice.size.should eq(1)
      call = response.choice.first.tool_call.not_nil!
      call.function.should eq(Crig::Completion::ToolFunction.new("lookup", input))
    end
  end

  it "composes native output and tools on the public model" do
    AnthropicNative::A::Client.new("key").completion_model(AnthropicNative::MODEL).composes_native_output_with_tools?.should be_true
  end

  it "distinguishes missing and null native citations while projecting neither" do
    [JSON.parse(%({"type":"text","text":"hello","citations":null})), JSON.parse(%({"type":"text","text":"hello"}))].each do |item|
      response = AnthropicNative.decode([item])
      response.choice.first.text.not_nil!.text.should eq("hello")
      response.choice.first.text.not_nil!.citations.should be_empty
      response.choice.first.native_item.should eq(item)
    end
  end
end
