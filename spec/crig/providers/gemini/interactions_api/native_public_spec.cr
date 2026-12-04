require "../../../../support/gemini_interactions_native"

private alias IP = GeminiInteractionsNative

private def public_interaction_steps(tool : Bool)
  JSON.parse(tool ? %([{"type":"thought","signature":"c2ln"},{"type":"model_output","content":[{"type":"text","text":"Checking."}]},{"type":"function_call","id":"c_1","name":"lookup","arguments":{"q":"x"}}]) : %([{"type":"model_output","content":[{"type":"text","text":"done"}]}])).as_a
end

private def public_interaction_body(steps : Array(JSON::Any), streamed : Bool, status = "completed")
  resource = JSON.parse({"id" => "int_1", "model" => IP::MODEL, "status" => status, "steps" => steps, "usage" => {"total_input_tokens" => 5, "total_output_tokens" => 2, "total_thought_tokens" => 1}}.to_json)
  return resource.to_json unless streamed
  events = steps.each_with_index.flat_map do |step, index|
    [{"event_type" => "step.start", "index" => index, "step" => step}.to_json,
     {"event_type" => "step.stop", "index" => index}.to_json]
  end
  events = events.to_a
  resource.as_h.delete("steps")
  events << {"event_type" => "interaction.completed", "interaction" => resource}.to_json
  events.map { |event| "data: #{event}\n\n" }.join
end

describe "public native Interactions consumers" do
  it "uses actual unary/SSE HTTP and stored native history with matching tool results" do
    [false, true].each do |streamed|
      attempts = 0
      server = LocalSpecServer.start do |context|
        attempts += 1
        context.response.content_type = streamed ? "text/event-stream" : "application/json"
        context.response.print(public_interaction_body(public_interaction_steps(attempts == 1), streamed, attempts == 1 ? "requires_action" : "completed"))
      end
      raise "localhost required" unless server
      begin
        model = IP::G::Client.new("key", server.base_url).interactions(IP::MODEL)
        request = IP.request(options: IP::O::GenerationOptions.new.reasoning(IP::O::Effort::High).seed(3))
        request.tools << IP::C::ToolDefinition.new("lookup", "lookup", JSON.parse("{}"))
        response = streamed ? model.stream(request).finish : model.call(request)
        response.origin.api.as_str.should eq("gemini.interactions")
        response.origin.provider.should eq("gcp.gemini")
        response.usage.output_tokens.should eq(3)
        response.choice.map(&.native_item).should eq(public_interaction_steps(true))
        call = response.tool_calls.first
        saved = IP::C::Message.from_json(response.message.not_nil!.to_json)
        follow = IP.request([IP::C::Message.user("q"), saved, IP::C::Message.from(call.result([IP::C::ToolResultContent.text("found")]))])
        follow.tools << IP::C::ToolDefinition.new("lookup", "lookup", JSON.parse("{}"))
        answer = streamed ? model.stream(follow).finish : model.call(follow)
        answer.choice.first.text.not_nil!.text.should eq("done")
        server.requests.each do |record|
          record.path.should eq("/v1beta/interactions")
          record.headers["x-goog-api-key"].should eq("key")
        end
        body = JSON.parse(server.requests.last.body)
        body["input"].as_a[1, 3].should eq(public_interaction_steps(true))
        body["input"].as_a.last.should eq(JSON.parse(%({"type":"function_result","name":"lookup","call_id":"c_1","result":"found"})))
        JSON.parse(server.requests.first.body)["generation_config"].should eq(JSON.parse(%({"thinking_level":"high","seed":3})))
      ensure
        server.close
      end
    end
  end

  it "executes a real streamed agent tool through the public native driver" do
    attempts = 0
    executed = [] of String
    server = LocalSpecServer.start do |context|
      attempts += 1
      context.response.content_type = "text/event-stream"
      context.response.print(public_interaction_body(public_interaction_steps(attempts == 1), true, attempts == 1 ? "requires_action" : "completed"))
    end
    raise "localhost required" unless server
    begin
      model = IP::G::Client.new("key", server.base_url).interactions(IP::MODEL)
      handle = Crig::ToolServerHandle.with_resolver("tools", ->(_name : String, arguments : String) { executed << arguments; "found" })
      runner = Crig::AgentRunner.new(model).static_tools([IP::C::ToolDefinition.new("lookup", "lookup", JSON.parse("{}"))]).tool_server_handle(handle).max_turns(2)
      done = nil.as(Crig::PromptResponse?)
      channel = runner.stream(IP::C::Message.user("q"))
      while item = channel.receive?
        raise item.error if item.is_a?(Crig::StreamError)
        done = item.response if item.is_a?(Crig::StreamDone)
      end
      executed.should eq([%({"q":"x"})])
      done.try(&.output).should eq("done")
      body = JSON.parse(server.requests.last.body)
      body["input"].as_a[1, 3].should eq(public_interaction_steps(true))
      body["input"].as_a.last["call_id"].as_s.should eq("c_1")
    ensure
      server.close
    end
  end
end
