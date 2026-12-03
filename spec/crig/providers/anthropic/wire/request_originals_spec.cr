require "../../../../support/anthropic_native"

private alias RO = AnthropicNative

describe "Messages original request history cells" do
  it "drop_block_joins_the_callers_thinking" do
    [{JSON.parse(%({"type":"adaptive","display":"summarized"})), JSON.parse(%({"type":"adaptive","display":"summarized","block_binding":{"prefix_mismatch_behavior":"drop_block"}}))},
     {JSON.parse(%({"type":"disabled"})), JSON.parse(%({"type":"disabled"}))}].each do |(thinking, expected)|
      request = RO.request(params: JSON::Any.new({"thinking" => thinking}))
      RO.sent(request, RO.wire("claude-opus-5-5"))["thinking"].should eq(expected)
    end
  end

  it "an_assistant_image_is_sent_as_its_placeholder" do
    image = RO::C::Image.new(RO::C::DocumentSourceKind.base64("aGk="), RO::C::ImageMediaType::PNG)
    block = RO::C::AssistantContent.new(RO::C::AssistantContent::Kind::Image, image: image)
    request = RO.request
    request.chat_history << RO::C::Message.assistant(RO::C::AssistantMessage.new([block]))
    RO.sent(request)["messages"][1]["content"].should eq(JSON.parse([{"type" => "text", "text" => RO::C::History::ASSISTANT_IMAGE_OMITTED}].to_json))
  end

  it "tool_results_lead_a_merged_user_message" do
    call = RO::C::AssistantContent.tool_call("toolu_1", "lookup", JSON.parse(%({"x":1})))
    result = RO::C::UserContent.new(RO::C::UserContent::Kind::ToolResult, tool_result: call.tool_call.not_nil!.result([RO::C::ToolResultContent.text("2")]))
    request = RO::C::Request::CompletionRequest.new(chat_history: [RO::C::Message.user("add"), RO::C::Message.assistant(RO::C::AssistantMessage.new([call])), RO::C::Message.user("also this"), RO::C::Message.user([RO::C::UserContent.text("and this"), result])], tools: [RO.tool])
    content = RO.sent(request)["messages"][2]["content"]
    content[0]["type"].as_s.should eq("tool_result")
    content[0]["tool_use_id"].as_s.should eq("toolu_1")
    content[1]["text"].as_s.should eq("also this")
    content[2]["text"].as_s.should eq("and this")
  end

  it "opus_4_8_preserves_system_message_after_a_code_execution_result_in_a_container" do
    wire = RO.wire("claude-opus-4-8")
    items = JSON.parse(%([{"type":"server_tool_use","id":"srvtoolu_1","name":"code_execution","input":{"code":"print(1)"}},{"type":"code_execution_tool_result","tool_use_id":"srvtoolu_1","content":{"type":"code_execution_result","stdout":"1","stderr":"","return_code":0,"content":[]}}])).as_a
    response = RO.decode(items, extras: JSON.parse(%({"container":{"id":"container_1","expires_at":"2026-10-03T00:00:00Z"}})), wire: wire)
    request = RO::C::Request::CompletionRequest.new(chat_history: [RO::C::Message.user("run it"), response.message.not_nil!, RO::C::Message.system("Answer in Spanish.")])
    body = RO.sent(request, wire)
    body["container"].as_s.should eq("container_1")
    body["system"]?.should be_nil
    body["messages"][1]["content"].should eq(JSON::Any.new(items))
    body["messages"][2]["role"].as_s.should eq("system")
    body["messages"][2]["content"][0]["text"].as_s.should eq("Answer in Spanish.")
  end
end
