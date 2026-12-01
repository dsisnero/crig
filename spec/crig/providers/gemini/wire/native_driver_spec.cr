require "../../../../spec_helper"

private alias GDC = Crig::Completion

describe "configured Gemini native driver requests" do
  it "uses native history and raw precedence through both driver modes" do
    Crig::Wire::Mode.values.each do |mode|
      wire = Crig::Providers::Gemini::GeminiConfig.new("k").completion("gemini-3-flash-preview")
      item = JSON.parse(%({"text":"answer","thoughtSignature":"c2ln","future":1}))
      turn = GDC::AssistantMessage.new([GDC::AssistantContent.text("answer").with_native(item)], GDC::Origin.new("gemini.generate_content", Crig::Providers::Gemini::PROVIDER_NAME, wire.model), GDC::StopReason.stop)
      request = GDC::Request::CompletionRequest.new(
        chat_history: [GDC::Message.user("q"), GDC::Message.assistant(turn), GDC::Message.user("next")],
        model: "gemini-3-flash-preview", preamble: "be brief", temperature: 0.5,
        tools: [GDC::ToolDefinition.new("lookup", "lookup", JSON.parse(%({"type":"object","additionalProperties":false})))],
        additional_params: JSON.parse(%({"generationConfig":{"temperature":0.9},"tools":[{"codeExecution":{}}],"future":true})),
      )
      reply = %({"candidates":[{"content":{"role":"model","parts":[{"text":"ok"}]},"finishReason":"STOP"}],"usageMetadata":{"promptTokenCount":1,"candidatesTokenCount":1}})
      transport = WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(reply)])
      driver = Crig::Driver::Model.new(wire, transport)
      response = mode.streaming? ? driver.stream(request).finish : driver.call(request)
      response.choice.first.text.try(&.text).should eq("ok")
      payload = transport.payloads.first
      body = JSON.parse(String.new(payload.body.bytes || raise "body"))
      body["contents"][1]["parts"][0].should eq(item)
      body["generationConfig"]["temperature"].as_f.should eq(0.9)
      body["tools"].as_a.size.should eq(2)
      body["tools"][0]["functionDeclarations"][0]["parametersJsonSchema"]["additionalProperties"].as_bool.should be_false
      body["tools"][1].should eq(JSON.parse(%({"codeExecution":{}})))
      body["systemInstruction"]["parts"][0]["text"].as_s.should eq("be brief")
      body["future"].as_bool.should be_true
      payload.request.resource.should contain(mode.streaming? ? ":streamGenerateContent?alt=sse&key=k" : ":generateContent?key=k")
      payload.framing.sse?.should eq(mode.streaming?)
    end
  end

  it "keeps cached declarations and tool results in both configured modes" do
    Crig::Wire::Mode.values.each do |mode|
      wire = Crig::Providers::Gemini::GeminiConfig.new("k").completion("gemini-3-flash-preview").with_cached_content("cachedContents/c")
      block = GDC::AssistantContent.tool_call("call", "lookup", JSON.parse("{}"))
      call = block.tool_call || raise "call"
      result = GDC::UserContent.new(GDC::UserContent::Kind::ToolResult, tool_result: call.error_result([GDC::ToolResultContent.json(JSON.parse(%({"failed":true})))]))
      request = GDC::Request::CompletionRequest.new(chat_history: [GDC::Message.user("q"), GDC::Message.assistant(GDC::AssistantMessage.new([block])), GDC::Message.user(result)])
      reply = %({"candidates":[{"content":{"parts":[{"text":"ok"}],"role":"model"},"finishReason":"STOP"}]})
      transport = WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(reply)])
      driver = Crig::Driver::Model.new(wire, transport)
      mode.streaming? ? driver.stream(request).finish : driver.call(request)
      body = JSON.parse(String.new(transport.payloads.first.body.bytes || raise "body"))
      body["cachedContent"].as_s.should eq("cachedContents/c")
      body["tools"]?.should be_nil
      body["contents"][2]["parts"][0]["functionResponse"]["response"].should eq(JSON.parse(%({"error":{"failed":true}})))
      body["contents"][2]["parts"][0]["functionResponse"]["id"].should eq(body["contents"][1]["parts"][0]["functionCall"]["id"])
    end
  end
end
