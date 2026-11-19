require "../../spec_helper"

# A tool output's wire form (upstream `tool::ToolOutput`, #2538). Its serde *is*
# the content list — there is no wrapper — and a read-back goes through the
# constructor, so an empty list is rejected at the boundary exactly as at
# construction.
private alias ToolOutput = Crig::Tool::ToolOutput

describe "a tool output's wire form" do
  it "writes itself as its content list" do
    ToolOutput.text("hello").to_json.should eq(%([{"type":"text","text":"hello"}]))

    ToolOutput.json(JSON.parse(%({"a":1}))).to_json.should eq(
      %([{"type":"json","value":{"a":1}}]),
    )
  end

  it "writes every content item, in order" do
    output = ToolOutput.content(
      Crig::OneOrMany(Crig::Completion::ToolResultContent).many([
        Crig::Completion::ToolResultContent.text("first"),
        Crig::Completion::ToolResultContent.json(JSON.parse(%({"second":true}))),
      ]),
    )

    output.to_json.should eq(
      %([{"type":"text","text":"first"},{"type":"json","value":{"second":true}}]),
    )
  end

  it "reads a content list back" do
    output = ToolOutput.from_json(%([{"type":"text","text":"hello"}]))

    output.as_text.should eq("hello")

    mixed = ToolOutput.from_json(
      %([{"type":"text","text":"first"},{"type":"json","value":{"second":true}}]),
    )
    mixed.content.len.should eq(2)
    mixed.content.first.as_text?.should eq("first")
    mixed.content.to_a.last.as_json?.should eq(JSON.parse(%({"second":true})))
  end

  it "refuses an empty content list, as construction does" do
    expect_raises(Exception) do
      ToolOutput.from_json(%([]))
    end
  end
end
