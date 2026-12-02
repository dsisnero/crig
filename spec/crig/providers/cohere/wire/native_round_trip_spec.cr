require "../../../../support/cohere_native"

private alias CN = CohereNative
private alias CC = Crig::Completion

describe "Cohere native family round trip" do
  it "defaults to the Compatibility API and opts into native by route and documents" do
    config = CN::W::CohereConfig.new("key")
    config.completion(CN::MODEL).route.should eq(CN::W::ChatRoute::Compatibility)
    CN.sent(route: CN::W::ChatRoute::Compatibility)[0].should eq("/compatibility/v1/chat/completions")
    CN.sent(route: CN::W::ChatRoute::Auto)[0].should eq("/compatibility/v1/chat/completions")
    request = CN.request
    request.documents << CC::Request::Document.new("harbor-1", "Dock Seven.")
    path, body = CN.sent(request, CN::W::ChatRoute::Auto, Crig::Wire::Mode::Streaming)
    path.should eq("/v2/chat")
    body["stream"].as_bool.should be_true
    body["documents"].should eq(JSON.parse(%([{"id":"harbor-1","data":{"text":"Dock Seven."}}])))
    CN.sent[1].as_h.has_key?("documents").should be_false
    path, body = CN.sent(request, CN::W::ChatRoute::Compatibility)
    path.should eq("/compatibility/v1/chat/completions")
    body["documents"]?.should be_nil
    body["messages"].to_json.should contain("Dock Seven.")
  end

  it "keeps citations, tool plans, opaque parts and calls as native items on unary decode" do
    message = JSON.parse(%({"content":[{"type":"thinking","thinking":"think"},{"type":"text","text":"Dock Seven.","future":1},{"type":"future","payload":1}],"tool_plan":"look up","tool_calls":[{"type":"function","id":"c1","function":{"name":"lookup","arguments":"{}"}}],"citations":[{"type":"TEXT_CONTENT","content_index":1,"start":0,"end":10,"text":"Dock Seven","sources":[{"type":"document","id":"harbor-1"}]}]}))
    message["citations"].as_a << JSON.parse(%({"type":"PLAN","start":0,"end":4,"text":"look","sources":[{"type":"document","id":"harbor-1"}]}))
    response = CN.decode([CN.reply(message, "TOOL_CALL")])
    response.origin.api.as_str.should eq("cohere.chat")
    response.choice.map(&.kind.to_s).should eq(%w[Reasoning Reasoning Text Opaque ToolCall])
    response.choice.all? { |block| !block.native_item.nil? || !block.opaque.nil? }.should be_true
    text = response.choice[2].text.should_not be_nil
    text.cited(text.citations.first).should eq("Dock Seven")
    call = response.tool_calls.first
    request = CN.request
    request.tools << CN.tool
    request.chat_history.concat([response.message.should_not(be_nil), CC::Message.user(CC::UserContent.new(CC::UserContent::Kind::ToolResult, tool_result: call.result([CC::ToolResultContent.text("found")]))), CC::Message.user("next")])
    body = CN.sent(request)[1]
    assistant = body["messages"][1]
    assistant["tool_plan"].as_s.should eq("look up")
    assistant["content"][1]["future"].as_i.should eq(1)
    assistant["content"][2].should eq(message["content"][2])
    assistant["citations"][0]["type"].as_s.should eq("PLAN")
    assistant["citations"][0]["content_index"]?.should be_nil
    assistant["citations"][1]["content_index"].as_i.should eq(1)
    body["messages"][2]["tool_call_id"].as_s.should eq("c1")
    other = CN.sent(request, CN::W::ChatRoute::Compatibility)[1]["messages"][1].to_json
    other.should_not contain("tool_plan")
    other.should_not contain("citations")
    other.should contain("Dock Seven.")
  end

  it "decodes parallel indexed content and argument fragments through the native fold" do
    events = [
      CN.event("content-start", 2, JSON.parse(%({"content":{"type":"text","text":""}}))),
      CN.event("content-delta", 2, JSON.parse(%({"content":{"text":"answer"}}))),
      CN.event("tool-plan-delta", message: JSON.parse(%({"tool_plan":"plan"}))),
      CN.event("tool-call-start", 0, JSON.parse(%({"tool_calls":{"id":"c1","type":"function","function":{"name":"lookup","arguments":""}}}))),
      CN.event("tool-call-delta", 0, JSON.parse(%({"tool_calls":{"function":{"arguments":"{}"}}}))),
      CN.event("tool-call-end", 0), CN.event("content-end", 2),
    ]
    response = CN.decode(CN.stream(events, "TOOL_CALL"), true)
    response.choice.map(&.kind.to_s).should eq(%w[Text Reasoning ToolCall])
    response.tool_calls.first.native.try(&.item["function"]["arguments"].as_s).should eq("{}")
    response.choice.first.native_item.try(&.["text"].as_s).should eq("answer")
  end
end

describe "Cohere Compatibility history native adoption" do
  it "a_compatibility_turn_replays_canonically_on_the_native_api" do
    reply = JSON.parse(%({"id":"chat-1","object":"chat.completion","model":"command-a-03-2025","choices":[{"index":0,"finish_reason":"tool_calls","message":{"role":"assistant","content":"Looking.","reasoning_content":"think","tool_calls":[{"id":"lookup_2","type":"function","function":{"name":"lookup","arguments":"{\\"q\\":\\"dock\\"}"}}]}}],"usage":{"prompt_tokens":3,"completion_tokens":2,"total_tokens":5}}))
    first = CN.request
    first.tools << CN.tool
    turn = CN.decode([reply], request: first, route: CN::W::ChatRoute::Auto)
    turn.origin.api.as_str.should eq("openai.chat")
    call = turn.tool_calls.first
    request = CC::Request::CompletionRequest.new(chat_history: [CC::Message.user("Which dock?"), (turn.message || raise "message"), CC::Message.from(call.result([CC::ToolResultContent.text("Dock Seven")])), CC::Message.user("next")], tools: [CN.tool])
    request.documents << CC::Request::Document.new("doc", "Dock Seven.")
    path, body = CN.sent(request, CN::W::ChatRoute::Auto)
    path.should eq("/v2/chat")
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":[{"type":"text","text":"think"},{"type":"text","text":"Looking."}],"tool_calls":[{"id":"lookup_2","type":"function","function":{"name":"lookup","arguments":"{\\"q\\":\\"dock\\"}"}}]})))
    body["messages"][2]["tool_call_id"].as_s.should eq("lookup_2")
  end

  it "a_reply_cut_short_on_either_api_is_truncated" do
    frames = [%({"type":"content-start","index":0,"delta":{"message":{"content":{"type":"text","text":"partial"}}}}),
              %({"id":"chat-1","object":"chat.completion.chunk","choices":[{"index":0,"delta":{"content":"partial"},"finish_reason":null}]})]
    frames.each do |frame|
      driver = Crig::Driver::Model.new(CN.wire, WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(frame)]))
      stream = driver.stream(CN.request)
      expect_raises(Crig::ProviderError) { stream.finish }
      stream.partial.choice.first.text.try(&.text).should eq("partial")
      stream.partial.choice.first.native_item.should be_nil
    end
  end
end
