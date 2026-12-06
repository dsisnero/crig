require "../../spec_helper"

# Upstream `tool/result_context.rs`: the published result metadata a tool hands
# back. A slot that is absent reads as nil, and one that does not decode is a
# `ToolContextError::Decode` whose cause stays reachable.
private struct ResultContextCounter
  include JSON::Serializable

  getter n : UInt32

  def initialize(@n : UInt32)
  end
end

describe Crig::Tool::ToolResultContext do
  it "reads a published slot by key" do
    context = Crig::Tool::ToolResultContext.new(
      {"ResultContextCounter" => JSON.parse(%({"n":7})), "label" => JSON.parse(%("ok"))},
    )

    context.get(ResultContextCounter, "ResultContextCounter").should eq(ResultContextCounter.new(7_u32))
    context.get(String, "label").should eq("ok")
    context.get(String, "absent").should be_nil
  end

  it "reports a slot that does not decode with its cause" do
    context = Crig::Tool::ToolResultContext.new(
      {"ResultContextCounter" => JSON.parse(%("not an object"))},
    )

    error = expect_raises(Crig::Tool::ToolContextError::Decode) do
      context.get(ResultContextCounter, "ResultContextCounter")
    end

    error.key.should eq("ResultContextCounter")
    error.source.should_not be_nil
  end

  it "keeps its keys in order in the document" do
    context = Crig::Tool::ToolResultContext.new(
      {"zulu" => JSON.parse("1"), "alpha" => JSON.parse("2")},
    )

    context.to_json.should eq(%({"alpha":2,"zulu":1}))
    Crig::Tool::ToolResultContext.from_json(%({"b":1,"a":2})).slots.keys.should eq(["a", "b"])
  end
end
