require "../../../spec_helper"

# Ported from `providers/openai/completion/tests.rs`
# `tool_choice_is_dropped_when_no_tool_is_advertised` (upstream #2613).
private def convert_request(tools : Array(Crig::Completion::ToolDefinition))
  request = Crig::Completion::Request::CompletionRequest.new(
    [Crig::Completion::Message.user("Hello")],
    tools: tools,
    tool_choice: Crig::Completion::ToolChoice.none,
  )
  openai_chat_body("gpt-4o-mini", request)
end

describe "OpenAI Chat tool_choice gating (v0.43)" do
  it "drops tool_choice when no tool is advertised" do
    convert_request([] of Crig::Completion::ToolDefinition).as_h.has_key?("tool_choice").should be_false
  end

  it "keeps tool_choice when a tool is advertised" do
    tool = Crig::Completion::ToolDefinition.new("add", "add two numbers", JSON.parse(%({"type":"object","properties":{}})))
    convert_request([tool])["tool_choice"].as_s.should eq("none")
  end
end
