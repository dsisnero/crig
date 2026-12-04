require "../../../spec_helper"

def make_tool_msg(call_id : String, content : Array(Crig::Completion::ToolResultContent))
  Crig::Completion::Message.user(
    Crig::Completion::UserContent.tool_result(Crig::Completion::CallId.from_wire(call_id), "tool", content)
  )
end

module Crig::Providers::OpenAI
  describe "multipart tool results" do
    it "single text tool result sends as string output" do
      text = Crig::OneOrMany(Crig::Completion::ToolResultContent).one(
        Crig::Completion::ToolResultContent.text("plain result")
      )
      msg = make_tool_msg("call_1", text.to_a)
      json = responses_input_items([msg]).find { |item| item["type"] == "function_call_output" } ||
             raise "the turn states no function_call_output"
      json["type"].as_s.should eq("function_call_output")
      json["call_id"].as_s.should eq("call_1")
      json["output"].as_s.should eq("plain result")
    end

    it "multipart tool result preserves multiple text blocks" do
      blocks = Crig::OneOrMany(Crig::Completion::ToolResultContent).many([
        Crig::Completion::ToolResultContent.text("first block"),
        Crig::Completion::ToolResultContent.text("second block"),
      ])
      msg = make_tool_msg("call_2", blocks.to_a)
      json = responses_input_items([msg]).find { |item| item["type"] == "function_call_output" } ||
             raise "the turn states no function_call_output"
      json["type"].as_s.should eq("function_call_output")
      json["call_id"].as_s.should eq("call_2")
      output = json["output"]
      output.as_a?.should be_truthy
      texts = output.as_a.map { |v| v["text"].as_s }
      texts.should eq(["first block", "second block"])
    end
  end
end
