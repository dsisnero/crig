require "../../../support/anthropic_native"

private alias AP = AnthropicNative

describe "Anthropic public native Messages round trips" do
  it "decodes unary and SSE replies, stores them and sends the actual tool-result continuation" do
    [false, true].each do |streamed|
      attempts = 0
      items = JSON.parse(%([{"type":"thinking","thinking":"look it up","signature":"sig"},{"type":"text","text":"Checking."},{"type":"tool_use","id":"c1","name":"lookup","input":{"q":"x"}}])).as_a
      server = LocalSpecServer.start do |context|
        attempts += 1
        content = attempts == 1 ? items : [JSON.parse(%({"type":"text","text":"done"}))]
        reason = attempts == 1 ? "tool_use" : "end_turn"
        context.response.content_type = streamed ? "text/event-stream" : "application/json"
        if streamed
          MessagesNativeHistory.reply(content.map_with_index { |item, index| MessagesNativeHistory.block(index, item) }, reason).each do |frame|
            context.response.print("data: #{frame.to_json}\n\n")
          end
        else
          context.response.print(MessagesNativeHistory.whole(content, reason).to_json)
        end
      end
      raise "localhost required" unless server
      begin
        config = AP::A::AnthropicConfig.new("key").with_base_url(server.base_url).with_beta("files-api-2025-04-14")
        model = AP::A::Client.from_config(config).completion_model(AP::MODEL)
        request = AP.request(tools: [AP.tool])
        response = streamed ? model.stream(request).finish : model.completion(request)
        response.origin.api.as_str.should eq("anthropic.messages")
        response.origin.provider.should eq("anthropic")
        response.origin.response_id.should eq("msg_1")
        response.tool_calls.first.function.arguments.should eq(JSON.parse(%({"q":"x"})))
        stored = AP::C::Message.from_json(response.message.not_nil!.to_json)
        call = response.tool_calls.first
        next_request = AP::C::Request::CompletionRequest.new(chat_history: [AP::C::Message.user("q"), stored, AP::C::Message.from(call.result([AP::C::ToolResultContent.text("found")])), AP::C::Message.user("next")], tools: [AP.tool])
        answer = streamed ? model.stream(next_request).finish : model.completion(next_request)
        answer.choice.first.text.not_nil!.text.should eq("done")
        server.requests.all? { |record| record.path == "/v1/messages" }.should be_true
        server.requests.all? { |record| record.headers["x-api-key"]? == "key" && record.headers["anthropic-beta"]? == "files-api-2025-04-14" }.should be_true
        body = JSON.parse(server.requests.last.body)
        body["messages"][1]["content"].should eq(JSON::Any.new(items))
        body["messages"][2]["content"][0]["tool_use_id"].as_s.should eq("c1")
        body["messages"][2]["content"][0]["content"][0]["text"].as_s.should eq("found")
        body["messages"][2]["content"][1]["text"].as_s.should eq("next")
      ensure
        server.close
      end
    end
  end

  it "executes an actual streamed agent tool and replays its signed reasoning" do
    attempts = 0
    executions = [] of String
    server = LocalSpecServer.start do |context|
      attempts += 1
      content = attempts == 1 ? JSON.parse(%([{"type":"thinking","thinking":"look it up","signature":"sig"},{"type":"tool_use","id":"c1","name":"lookup","input":{"q":"x"}}])).as_a : [JSON.parse(%({"type":"text","text":"done"}))]
      context.response.content_type = "text/event-stream"
      MessagesNativeHistory.reply(content.map_with_index { |item, index| MessagesNativeHistory.block(index, item) }, attempts == 1 ? "tool_use" : "end_turn").each { |frame| context.response.print("data: #{frame.to_json}\n\n") }
    end
    raise "localhost required" unless server
    begin
      model = AP::A::Client.new("key", server.base_url).completion_model(AP::MODEL)
      handle = Crig::ToolServerHandle.with_resolver("tools", ->(_name : String, arguments : String) { executions << arguments; "found" })
      runner = Crig::AgentRunner.new(model).static_tools([AP.tool]).tool_server_handle(handle).max_turns(2)
      done = nil.as(Crig::PromptResponse?)
      channel = runner.stream(AP::C::Message.user("q"))
      while item = channel.receive?
        raise item.error if item.is_a?(Crig::StreamError)
        done = item.response if item.is_a?(Crig::StreamDone)
      end
      executions.should eq([%({"q":"x"})])
      done.try(&.output).should eq("done")
      body = JSON.parse(server.requests.last.body)
      body["messages"][1]["content"][0]["signature"].as_s.should eq("sig")
      body["messages"][2]["content"][0]["tool_use_id"].as_s.should eq("c1")
      body["messages"][2]["content"][0]["content"][0]["text"].as_s.should eq("found")
    ensure
      server.close
    end
  end
end

describe "public Messages partial replies" do
  it "retains canonical partial text after truncation or failure and requires explicit continuation" do
    [false, true].each do |failed|
      server = LocalSpecServer.start do |context|
        context.response.content_type = "text/event-stream"
        frames = JSON.parse(%([{"type":"message_start","message":{"id":"partial","model":"claude-sonnet-4-6","content":[],"usage":{"input_tokens":1}}},{"type":"content_block_start","index":0,"content_block":{"type":"text","text":"partial"}}])).as_a
        frames << JSON.parse(%({"type":"error","error":{"type":"overloaded_error","message":"busy"}})) if failed
        frames.each { |frame| context.response.print("data: #{frame.to_json}\n\n") }
      end
      raise "localhost required" unless server
      begin
        model = AP::A::Client.new("key", server.base_url).completion_model(AP::MODEL)
        stream = model.stream(AP.request)
        expect_raises(Crig::ProviderError) { stream.finish }
        partial = stream.partial
        partial.choice.first.text.not_nil!.text.should eq("partial")
        partial.choice.first.native_item.should be_nil
        request = AP.request
        request.chat_history << partial.message.not_nil!
        AP.sent(request)["messages"].as_a.size.should eq(1)
        continued = AP.request
        continued.chat_history << AP::C::Message.assistant(partial.continued(partial.choice))
        AP.sent(continued)["messages"][1]["content"][0]["text"].as_s.should eq("partial")
      ensure
        server.close
      end
    end
  end
end
