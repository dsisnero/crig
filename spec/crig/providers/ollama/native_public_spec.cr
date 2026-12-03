require "../../../support/ollama_native"

private alias OP = OllamaNative

describe "Ollama public native and Compatibility round trips" do
  it "uses the default /v1 and explicit /api/chat through actual unary and streamed HTTP" do
    {% for native in [false, true] %}
      native = {{native}}
      [false, true].each do |streamed|
        attempts = 0
        server = LocalSpecServer.start do |context|
          attempts += 1
          if native
            context.response.content_type = streamed ? "application/x-ndjson" : "application/json"
            message = attempts == 1 ? JSON.parse(%({"content":"Checking.","thinking":"look it up","tool_calls":[{"id":"c1","function":{"index":3,"name":"lookup","arguments":{"q":"x"}}}]})) : JSON.parse(%({"content":"done"}))
            context.response.print(OP.whole(message).to_json + (streamed ? "\n" : ""))
          else
            context.response.content_type = streamed ? "text/event-stream" : "application/json"
            choice = attempts == 1 ? JSON.parse(%({"role":"assistant","content":"Checking.","reasoning_content":"look it up","tool_calls":[{"id":"c1","index":0,"type":"function","function":{"name":"lookup","arguments":"{\\"q\\":\\"x\\"}"}}]})) : JSON.parse(%({"role":"assistant","content":"done"}))
            key = streamed ? "delta" : "message"
            body = JSON.parse({"id" => "chat_1", "object" => streamed ? "chat.completion.chunk" : "chat.completion", "model" => OP::MODEL, "choices" => [{"index" => 0, key => choice, "finish_reason" => attempts == 1 ? "tool_calls" : "stop"}], "usage" => {"prompt_tokens" => 12, "completion_tokens" => 7, "total_tokens" => 19}}.to_json)
            context.response.print(streamed ? "data: #{body.to_json}\n\ndata: [DONE]\n\n" : body.to_json)
          end
        end
        raise "localhost required" unless server
        begin
          config = OP::W::OllamaConfig.new(server.base_url, "proxy-key")
          client = OP::W::Client.from_config(config)
          # Both concrete public model adapters use the same shared driver.
          model = {% if native %} client.native_completion_model(OP::MODEL) {% else %} client.completion_model(OP::MODEL) {% end %}
          request = OP.request
          request.tools << OP.tool
          response = streamed ? model.stream(request).finish : model.completion(request)
          response.origin.api.as_str.should eq(native ? "ollama.chat" : "openai.chat")
          response.origin.provider.should eq("ollama")
          response.usage.input_tokens.should eq(12)
          call = response.tool_calls.first
          call.function.arguments.should eq(JSON.parse(%({"q":"x"})))
          saved = OP::C::Message.from_json((response.message || raise "message").to_json)
          next_request = OP::C::Request::CompletionRequest.new(chat_history: [OP::C::Message.user("q"), saved, OP::C::Message.from(call.result([OP::C::ToolResultContent.text("found")])), OP::C::Message.user("next")], tools: [OP.tool])
          answer = streamed ? model.stream(next_request).finish : model.completion(next_request)
          OP.blocks(answer).should eq([{"text", "done"}])
          server.requests.all? { |record| record.path == (native ? "/api/chat" : "/v1/chat/completions") }.should be_true
          server.requests.all? { |record| record.headers["Authorization"]? == "Bearer proxy-key" }.should be_true
          sent = JSON.parse(server.requests.last.body)
          sent["messages"][1][native ? "thinking" : "reasoning_content"].as_s.should eq("look it up")
          sent["messages"][1]["tool_calls"][0]["id"].as_s.should eq("c1")
          sent["messages"][2]["tool_call_id"].as_s.should eq("c1")
          sent["messages"][2]["content"].as_s.should eq("found")
          if native
            sent["messages"][1]["tool_calls"][0]["function"]["index"].as_i.should eq(3)
            sent["messages"][2]["tool_name"].as_s.should eq("lookup")
          end
        ensure
          server.close
        end
      end
    {% end %}
  end

  it "executes an actual native streamed tool once and replays its reasoning and result" do
    attempts = 0
    executions = [] of String
    server = LocalSpecServer.start do |context|
      attempts += 1
      context.response.content_type = "application/x-ndjson"
      message = attempts == 1 ? JSON.parse(%({"content":"","thinking":"look it up","tool_calls":[{"id":"c1","function":{"name":"lookup","arguments":{"q":"x"}}}]})) : JSON.parse(%({"content":"done"}))
      context.response.print(OP.whole(message).to_json + "\n")
    end
    raise "localhost required" unless server
    begin
      model = OP::W::Client.from_config(OP::W::OllamaConfig.new(server.base_url)).native_completion_model(OP::MODEL)
      handle = Crig::ToolServerHandle.with_resolver("tools", ->(_name : String, arguments : String) { executions << arguments; "found" })
      runner = Crig::AgentRunner.new(model).static_tools([OP.tool]).tool_server_handle(handle).max_turns(2)
      done = nil.as(Crig::PromptResponse?)
      channel = runner.stream(OP::C::Message.user("q"))
      while item = channel.receive?
        raise item.error if item.is_a?(Crig::StreamError)
        done = item.response if item.is_a?(Crig::StreamDone)
      end
      executions.should eq([%({"q":"x"})])
      done.try(&.output).should eq("done")
      sent = JSON.parse(server.requests.last.body)
      sent["messages"][1]["thinking"].as_s.should eq("look it up")
      sent["messages"][2]["tool_call_id"].as_s.should eq("c1")
      sent["messages"][2]["content"].as_s.should eq("found")
    ensure
      server.close
    end
  end

  it "exposes both wire models and preserves stored daemon settings without its secret" do
    config = OP::W::OllamaConfig.new("http://daemon.test/root", "key")
    client = OP::W::Client.from_config(config)
    client.completion("qwen3").wire.describe.api.should eq("openai.chat")
    client.native_completion("qwen3").wire.describe.api.should eq("ollama.chat")
    native = config.native_completion("qwen3")
    stored = native.to_json
    stored.should_not contain(%("key"))
    reloaded = OP::W::Wire::Chat.from_json(stored)
    reloaded.provider.api_key.empty?.should be_true
    reloaded.provider.base_url.should eq("http://daemon.test/root")
    compat = config.completion("qwen3")
    reloaded_compat = Crig::Providers::OpenAI::Wire::Chat::ChatWire.from_json(compat.to_json)
    reloaded_compat.provider.api_key.empty?.should be_true
    reloaded_compat.provider.base_url.should eq("http://daemon.test/root/v1")
  end
end
