require "../../../support/gemini_native"

private alias GP = GeminiNative

describe "Gemini public native GenerateContent round trips" do
  it "uses unary and SSE HTTP, persists native history and sends matching results" do
    [false, true].each do |streamed|
      attempts = 0
      resources = [] of String
      parts = JSON.parse(%([{"text":"look it up","thought":true,"thoughtSignature":"c2ln"},{"text":"Checking."},{"functionCall":{"id":"c1","name":"lookup","args":{"q":"x"}},"thoughtSignature":"Y2FsbA=="}])).as_a
      server = LocalSpecServer.start do |context|
        attempts += 1
        resources << context.request.resource
        content = attempts == 1 ? parts : [JSON.parse(%({"text":"done"}))]
        reply = GeminiNativeHistory.chunk(content, "STOP")
        reply.as_h["responseId"] = JSON::Any.new("reply_#{attempts}")
        reply.as_h["usageMetadata"] = JSON.parse(%({"promptTokenCount":5,"candidatesTokenCount":2,"thoughtsTokenCount":1}))
        context.response.content_type = streamed ? "text/event-stream" : "application/json"
        context.response.print(streamed ? "data: #{reply.to_json}\n\n" : reply.to_json)
      end
      raise "localhost required" unless server
      begin
        model = GP::G::Client.new("key", server.base_url).completion_model(GP::MODEL)
        request = GP.request(GP::O::GenerationOptions.new.reasoning(GP::O::Effort::Low).top_p(0.5))
        request.tools << GP.tool
        response = streamed ? model.stream(request).finish : model.completion(request)
        response.origin.api.as_str.should eq("gemini.generate_content")
        response.origin.provider.should eq("gcp.gemini")
        response.origin.response_id.should eq("reply_1")
        response.usage.input_tokens.should eq(5)
        response.usage.output_tokens.should eq(3)
        response.choice.map(&.native_item).should eq(parts)
        call = response.tool_calls.first
        call.function.arguments.should eq(JSON.parse(%({"q":"x"})))
        saved = GP::C::Message.from_json(response.message.not_nil!.to_json)
        next_request = GP::C::Request::CompletionRequest.new(chat_history: [GP::C::Message.user("q"), saved, GP::C::Message.from(call.result([GP::C::ToolResultContent.text("found")])), GP::C::Message.user("next")], tools: [GP.tool])
        answer = streamed ? model.stream(next_request).finish : model.completion(next_request)
        answer.choice.first.text.not_nil!.text.should eq("done")
        server.requests.each_with_index do |record, index|
          uri = URI.parse(resources[index])
          uri.path.should eq("/v1beta/models/#{GP::MODEL}:#{streamed ? "streamGenerateContent" : "generateContent"}")
          HTTP::Params.parse(uri.query || "")["key"].should eq("key")
          HTTP::Params.parse(uri.query || "")["alt"]?.should eq(streamed ? "sse" : nil)
        end
        first = JSON.parse(server.requests.first.body)
        first["generationConfig"]["thinkingConfig"]["thinkingLevel"].as_s.should eq("low")
        first["generationConfig"]["topP"].as_f.should eq(0.5)
        body = JSON.parse(server.requests.last.body)
        body["contents"][1]["parts"].should eq(JSON::Any.new(parts))
        result = body["contents"][2]["parts"][0]["functionResponse"]
        result["id"].as_s.should eq("c1")
        result["name"].as_s.should eq("lookup")
        result["response"]["result"].as_s.should eq("found")
      ensure
        server.close
      end
    end
  end

  it "executes an actual streamed tool and replays its signatures and result once" do
    attempts = 0
    executed = [] of String
    server = LocalSpecServer.start do |context|
      attempts += 1
      parts = attempts == 1 ? JSON.parse(%([{"text":"look it up","thought":true,"thoughtSignature":"c2ln"},{"functionCall":{"id":"c1","name":"lookup","args":{"q":"x"}},"thoughtSignature":"Y2FsbA=="}])).as_a : [JSON.parse(%({"text":"done"}))]
      context.response.content_type = "text/event-stream"
      context.response.print("data: #{GeminiNativeHistory.chunk(parts, "STOP").to_json}\n\n")
    end
    raise "localhost required" unless server
    begin
      model = GP::G::Client.new("key", server.base_url).completion_model(GP::MODEL)
      handle = Crig::ToolServerHandle.with_resolver("tools", ->(_name : String, arguments : String) { executed << arguments; "found" })
      runner = Crig::AgentRunner.new(model).static_tools([GP.tool]).tool_server_handle(handle).max_turns(2)
      done = nil.as(Crig::PromptResponse?)
      channel = runner.stream(GP::C::Message.user("q"))
      while item = channel.receive?
        raise item.error if item.is_a?(Crig::StreamError)
        done = item.response if item.is_a?(Crig::StreamDone)
      end
      executed.should eq([%({"q":"x"})])
      done.try(&.output).should eq("done")
      body = JSON.parse(server.requests.last.body)
      body["contents"][1]["parts"][0]["thoughtSignature"].as_s.should eq("c2ln")
      body["contents"][2]["parts"][0]["functionResponse"]["id"].as_s.should eq("c1")
    ensure
      server.close
    end
  end
end

describe "public GenerateContent recovery and settings" do
  it "retains canonical partial output after a cut or failed stream" do
    [false, true].each do |failed|
      server = LocalSpecServer.start do |context|
        context.response.content_type = "text/event-stream"
        context.response.print("data: #{GeminiNativeHistory.chunk([JSON.parse(%({"text":"partial"}))]).to_json}\n\n")
        context.response.print("data: {\"error\":{\"code\":503,\"status\":\"UNAVAILABLE\",\"message\":\"busy\"}}\n\n") if failed
      end
      raise "localhost required" unless server
      begin
        model = GP::G::Client.new("key", server.base_url).completion_model(GP::MODEL)
        stream = model.stream(GP.request)
        expect_raises(Crig::ProviderError) { stream.finish }
        partial = stream.partial
        partial.choice.first.text.not_nil!.text.should eq("partial")
        partial.choice.first.native_item.should be_nil
        request = GP.request
        request.chat_history << partial.message.not_nil!
        GP.sent(request)["contents"].as_a.size.should eq(1)
        request = GP.request
        request.chat_history << GP::C::Message.assistant(partial.continued(partial.choice))
        GP.sent(request)["contents"][1]["parts"][0]["text"].as_s.should eq("partial")
      ensure
        server.close
      end
    end
  end

  it "uses the public wire's cache and thought-replay settings" do
    model = GP::G::Client.new("key").completion_model(GP::MODEL).with_cached_content("cachedContents/public")
      .with_thought_replay(GP::G::ThoughtReplay::CurrentTurn)
    model.wire.thought_replay.should eq(GP::G::ThoughtReplay::CurrentTurn)
    GP.sent(GP.request, model.wire)["cachedContent"].as_s.should eq("cachedContents/public")
    conflict = GP::C::Request::CompletionRequest.new(chat_history: [GP::C::Message.user("q")], preamble: "conflict")
    expect_raises(Crig::EncodeError, /cached content/) { GP.sent(conflict, model.wire) }
  end
end

describe "public GenerateContent cache-book consumer" do
  it "calls the native wire through the public model's cache-book driver" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(GeminiNativeHistory.chunk([JSON.parse(%({"text":"cached driver answer"}))], "STOP").to_json)
    end
    raise "localhost required" unless server
    begin
      model = GP::G::Client.new("key", server.base_url).completion_model(GP::MODEL)
      cached = model.caching(GP::G::Caching::CacheBook.new)
      cached.wire.should be(model.wire)
      cached.call(GP.request).choice.first.text.not_nil!.text.should eq("cached driver answer")
      server.requests.size.should eq(1)
      server.requests[0].path.should eq("/v1beta/models/#{GP::MODEL}:generateContent")
    ensure
      server.close
    end
  end
end
