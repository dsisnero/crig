require "../../../support/cohere_native"

private alias CP = CohereNative
private alias CPC = Crig::Completion

private def cohere_public_model(base_url : String, route = CP::W::ChatRoute::Native)
  CP::W::Client.new("key", base_url).completion_model(CP::MODEL).with_route(route)
end

describe "public Cohere native HTTP round trip" do
  it "preserves actual unary and streamed history through storage and the next native request" do
    [false, true].each do |streamed|
      attempts = 0
      message = JSON.parse(%({"role":"assistant","tool_plan":"lookup","content":[{"type":"text","text":"Dock Seven.","future":1}],"tool_calls":[{"id":"c1","type":"function","function":{"name":"lookup","arguments":"{}"}}],"citations":[{"content_index":0,"start":0,"end":10,"text":"Dock Seven","sources":[{"type":"document","id":"d"}]}]}))
      server = LocalSpecServer.start do |context|
        attempts += 1
        reply = CP.reply(attempts == 1 ? message : JSON.parse(%({"content":[{"type":"text","text":"done"}]})), attempts == 1 ? "TOOL_CALL" : "COMPLETE")
        context.response.headers["x-debug-trace-id"] = "trace-1"
        context.response.content_type = streamed ? "text/event-stream" : "application/json"
        context.response.print(streamed ? "data: #{reply.to_json}\n\n" : reply.to_json)
      end
      raise "localhost required" unless server
      begin
        model = cohere_public_model(server.base_url)
        request = CP.request
        request.tools << CP.tool
        response = streamed ? model.stream(request).finish : model.completion(request)
        response.provider_request_id.should eq("trace-1")
        response.origin.api.as_str.should eq("cohere.chat")
        response.choice.map(&.kind.to_s).should eq(%w[Reasoning Text ToolCall])
        call = response.tool_calls.first
        saved = CPC::Message.from_json((response.message || raise "message").to_json)
        next_request = CPC::Request::CompletionRequest.new(chat_history: [CPC::Message.user("q"), saved, CPC::Message.from(call.result([CPC::ToolResultContent.text("found")])), CPC::Message.user("next")], tools: [CP.tool])
        answer = streamed ? model.stream(next_request).finish : model.completion(next_request)
        answer.choice.first.text.try(&.text).should eq("done")
        sent = JSON.parse(server.requests.last.body)
        assistant = sent["messages"][1]
        assistant["tool_plan"].as_s.should eq("lookup")
        assistant["content"][0]["future"].as_i.should eq(1)
        assistant["citations"][0]["content_index"].as_i.should eq(0)
        sent["messages"][2]["tool_call_id"].as_s.should eq("c1")
        sent["messages"][2]["content"][0]["text"].as_s.should eq("found")
        server.requests.all? { |record| record.path == "/v2/chat" }.should be_true
      ensure
        server.close
      end
    end
  end

  it "uses the shared runner to execute an actual streamed native call once and replay its native plan" do
    attempts = 0
    executions = [] of String
    server = LocalSpecServer.start do |context|
      attempts += 1
      context.response.content_type = "text/event-stream"
      events = if attempts == 1
                 [CP.event("tool-plan-delta", message: JSON.parse(%({"tool_plan":"look up"}))),
                  CP.event("tool-call-start", 0, JSON.parse(%({"tool_calls":{"id":"c1","type":"function","function":{"name":"lookup","arguments":""}}}))),
                  CP.event("tool-call-delta", 0, JSON.parse(%({"tool_calls":{"function":{"arguments":"{}"}}}))), CP.event("tool-call-end", 0)]
               else
                 [CP.event("content-start", 0, JSON.parse(%({"content":{"type":"text","text":"done"}}))), CP.event("content-end", 0)]
               end
      CP.stream(events, attempts == 1 ? "TOOL_CALL" : "COMPLETE").each { |event| context.response.print("data: #{event.to_json}\n\n") }
    end
    raise "localhost required" unless server
    begin
      handle = Crig::ToolServerHandle.with_resolver("tools", ->(_name : String, args : String) { executions << args; "found" })
      runner = Crig::AgentRunner.new(cohere_public_model(server.base_url)).static_tools([CP.tool]).tool_server_handle(handle).max_turns(2)
      result = nil.as(Crig::PromptResponse?)
      items = [] of Crig::DriveItem
      channel = runner.stream(CPC::Message.user("q"))
      while item = channel.receive?
        raise item.error if item.is_a?(Crig::StreamError)
        items << item.as(Crig::DriveItem)
      end
      fragments = SpecNative.arguments(items)
      result = items.compact_map { |item| item.as?(Crig::StreamDone).try(&.response) }.first?
      result.try(&.output).should eq("done")
      executions.should eq(["{}"])
      fragments.should eq(["{}"])
      sent = JSON.parse(server.requests.last.body)
      sent["messages"][1]["tool_plan"].as_s.should eq("look up")
      sent["messages"][1]["tool_calls"][0]["id"].as_s.should eq("c1")
      sent["messages"][2]["content"][0]["text"].as_s.should eq("found")
    ensure
      server.close
    end
  end

  it "defaults public calls to Compatibility and rebuilds their history canonically when switched to native" do
    attempts = 0
    server = LocalSpecServer.start do |context|
      attempts += 1
      context.response.content_type = "application/json"
      context.response.print(attempts == 1 ? %({"id":"chat-1","object":"chat.completion","model":"command-a-03-2025","choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":"Looking.","reasoning_content":"think"}}],"usage":{"prompt_tokens":3,"completion_tokens":2,"total_tokens":5}}) : CP.reply.to_json)
    end
    raise "localhost required" unless server
    begin
      model = CP::W::Client.new("key", server.base_url).completion_model(CP::MODEL)
      response = model.completion(CP.request)
      response.origin.api.as_str.should eq("openai.chat")
      server.requests.first.path.should eq("/compatibility/v1/chat/completions")
      request = CP.request
      request.chat_history << (response.message || raise "message")
      request.chat_history << CPC::Message.user("next")
      model.with_route(CP::W::ChatRoute::Native).completion(request)
      sent = JSON.parse(server.requests.last.body)
      server.requests.last.path.should eq("/v2/chat")
      sent["messages"][1].to_json.should_not contain("reasoning_content")
      sent["messages"][1]["content"].should eq(JSON.parse(%([{"type":"text","text":"think"},{"type":"text","text":"Looking."}])))
    ensure
      server.close
    end
  end
end
