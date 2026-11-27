require "../../spec_helper"

describe Crig::Completion::ToolFunction do
  it "loads stored arguments through object normalization" do
    {"null" => "{}", %({"q":1}).to_json => %({"q":1}), "{}" => "{}"}.each do |arguments, expected|
      function = Crig::Completion::ToolFunction.from_json(%({"name":"search","arguments":#{arguments}}))
      function.arguments_value.should eq(JSON.parse(expected))
      function.invalid_arguments.should be_nil
    end
    Crig::Completion::ToolFunction.from_json(%({"name":"search"})).arguments_value.should eq(JSON.parse("{}"))
  end

  it "retains non-object arguments and a cut-off object's readable prefix" do
    {"null".to_json => "{}", "[1]" => "{}", "42" => "{}", %({"q":"ab) => %({"q":"ab"}), %({"x":1,"lost":) => %({"x":1}), %({"x":[1,2,) => %({"x":[1,2]})}.each do |text, expected|
      function = Crig::Completion::ToolFunction.parse("search", text)
      function.arguments_value.should eq(JSON.parse(expected))
      function.invalid_arguments.should eq(text)
      Crig::Completion::ToolFunction.from_json(function.to_json).invalid_arguments.should eq(text)
    end
  end

  it "unwraps once and treats blank argument text as an empty object" do
    ["", "  ", "null", "{}", "{}".to_json].each do |text|
      function = Crig::Completion::ToolFunction.parse("search", text)
      function.arguments_value.should eq(JSON.parse("{}"))
      function.invalid_arguments.should be_nil
    end
    function = Crig::Completion::ToolFunction.new("search", JSON.parse("[1]"))
    function.arguments_value.should eq(JSON.parse("{}"))
    function.invalid_arguments.should eq("[1]")
  end
end
