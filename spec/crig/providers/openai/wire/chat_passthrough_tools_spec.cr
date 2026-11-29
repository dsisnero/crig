require "../../../../spec_helper"

private alias PtC = Crig::Completion
private alias PtW = Crig::Providers::OpenAI::Wire

private def passthrough_tools_body(dialect : PtW::Dialect, request : PtC::Request::CompletionRequest, strict : Bool = false)
  wire = Crig::Providers::OpenAI::OpenAIConfig.with_key(dialect, "key").chat("model")
  wire = wire.with_strict_tools if strict
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

private def passthrough_typed_tool
  PtC::ToolDefinition.new("builder_tool", "typed", JSON.parse(%({"type":"object","properties":{}})))
end

describe "Native Chat passthrough tools" do
  # Pinned request_tests.rs::passthrough_tools_join_the_typed_ones, both wires.
  it "appends all raw tools in order on OpenAI and Groq" do
    [PtW::Dialects::OPENAI, PtW::Dialects::GROQ].each do |dialect|
      request = PtC::Request::CompletionRequest.new(
        chat_history: [PtC::Message.user("Hello")], tools: [passthrough_typed_tool],
        additional_params: JSON.parse(%({"tools":[{"type":"function","function":{"name":"params_tool","description":"from additional_params","parameters":{"type":"object"}}},{"type":"browser_search"}]})),
      )
      body = passthrough_tools_body(dialect, request)
      body["tools"].as_a.map { |tool| tool["function"]?.try(&.["name"].as_s) || tool["type"].as_s }.should eq(["builder_tool", "params_tool", "browser_search"])
      body.as_h.has_key?("compound_custom").should be_false
    end
  end

  it "sanitizes only typed tools in strict mode and keeps arbitrary raw fields" do
    raw = JSON.parse(%({"tools":[{"type":"function","function":{"name":"raw","parameters":{"type":"object"},"vendor":"kept"}},{"type":"custom","custom":{"name":"code","format":{"type":"text"}}}]}))
    request = PtC::Request::CompletionRequest.new(chat_history: [PtC::Message.user("q")], tools: [passthrough_typed_tool], additional_params: raw)
    body = passthrough_tools_body(PtW::Dialects::OPENAI, request, strict: true)
    body["tools"][0]["function"]["strict"].as_bool.should be_true
    body["tools"][0]["function"]["parameters"]["additionalProperties"].as_bool.should be_false
    body["tools"].as_a[1..].should eq(raw["tools"].as_a)
  end

  it "still passes raw tools to a dialect that ignores typed tools and choice" do
    raw = JSON.parse(%({"tools":[{"type":"browser_search"}]}))
    request = PtC::Request::CompletionRequest.new(chat_history: [PtC::Message.user("q")], tools: [passthrough_typed_tool], tool_choice: PtC::ToolChoice.required, additional_params: raw)
    body = passthrough_tools_body(PtW::Dialects::HYPERBOLIC, request)
    body["tools"].should eq(raw["tools"])
    body.as_h.has_key?("tool_choice").should be_false
  end

  it "releases a deferred schema after a raw tool has been answered" do
    call = PtC::AssistantContent.tool_call("call_1", "browser_search", JSON.parse(%({"q":1})))
    result = (call.tool_call || raise "call").result([PtC::ToolResultContent.text("found")])
    content = PtC::UserContent.new(PtC::UserContent::Kind::ToolResult, tool_result: result)
    request = PtC::Request::CompletionRequest.new(
      chat_history: [PtC::Message.user("q"), PtC::Message.assistant(PtC::AssistantMessage.new([call])), PtC::Message.user([content])],
      output_schema: JSON.parse(%({"type":"object","properties":{}})),
      additional_params: JSON.parse(%({"tools":[{"type":"function","function":{"name":"browser_search","parameters":{}}}]})),
    )
    body = passthrough_tools_body(PtW::Dialects::GROQ, request)
    body["messages"][2]["role"].as_s.should eq("tool")
    body["response_format"]["type"].as_s.should eq("json_schema")
    body["response_format"]["json_schema"]["strict"].as_bool.should be_true
  end
end
