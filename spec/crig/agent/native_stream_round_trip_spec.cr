require "../../spec_helper"

private alias NRC = Crig::Completion

private def native_turn_body(output : String, id = "reply")
  %({"id":"#{id}","status":"completed","model":"reported","output":#{output},"usage":{"input_tokens":2,"output_tokens":1,"total_tokens":3}})
end

private def native_text_item(text = "answer", id = "msg")
  %({"type":"message","id":"#{id}","role":"assistant","status":"completed","content":[{"type":"output_text","text":"#{text}","annotations":[]}],"vendor":"kept"})
end

private def native_public_model(base_url : String)
  Crig::Providers::OpenAI::ResponsesCompletionModel.new(Crig::Providers::OpenAI::Client.new("key", base_url), "gpt-4o")
end

private def native_runner_result(runner)
  result = nil.as(Crig::PromptResponse?)
  channel = runner.stream(NRC::Message.user("question"))
  while item = channel.receive?
    raise item.error if item.is_a?(Crig::StreamError)
    result = item.response if item.is_a?(Crig::StreamDone)
  end
  result || raise "run did not finish"
end

describe "public native stream to runtime history" do
  it "preserves folded origin, opaque/native blocks and ordering through history save and next request" do
    output = "[#{native_text_item},{\"type\":\"web_search_call\",\"id\":\"ws\",\"status\":\"completed\",\"action\":{\"type\":\"search\",\"query\":\"q\"}},{\"type\":\"reasoning\",\"id\":\"rs\",\"summary\":[{\"type\":\"summary_text\",\"text\":\"plan\"}],\"encrypted_content\":\"cipher\"},#{native_text_item("tail", "msg_tail")}]"
    requests = 0
    server = LocalSpecServer.start do |context|
      requests += 1
      body = native_turn_body(output)
      if requests == 1
        context.response.content_type = "text/event-stream"
        context.response.print("data: {\"type\":\"response.completed\",\"response\":#{body}}\n\n")
      else
        context.response.content_type = "application/json"
        context.response.print(body)
      end
    end
    raise "localhost required" unless server
    begin
      model = native_public_model(server.base_url)
      result = native_runner_result(Crig::AgentRunner.new(model))
      history = result.messages.should_not be_nil
      turn = history.last
      turn.origin.try(&.provider).should eq("openai")
      turn.origin.try(&.model).should eq("gpt-4o")
      blocks = turn.content.to_a.map(&.as(NRC::AssistantContent))
      blocks.map(&.kind.to_s).should eq(%w[Text Opaque Reasoning Text])
      blocks[0].native_item.try(&.["vendor"].as_s).should eq("kept")
      blocks[1].opaque.try(&.replay?).should be_true
      blocks[2].native_item.try(&.["encrypted_content"].as_s).should eq("cipher")
      saved = history.map { |message| NRC::Message.from_json(message.to_json) }
      model.completion(NRC::Request::CompletionRequest.new(chat_history: saved + [NRC::Message.user("again")]))
      input = JSON.parse(server.requests.last.body)["input"].as_a
      input.should contain(JSON.parse(native_text_item))
      input.should contain(blocks[2].native_item)
    ensure
      server.close
    end
  end

  it "keeps malformed raw arguments in both public modes and returns exact feedback instead of executing them" do
    attempts = 0
    server = LocalSpecServer.start do |context|
      attempts += 1
      output = attempts <= 2 ? %([{"type":"function_call","id":"fc","call_id":"call_1","name":"lookup","arguments":"{not json","status":"completed"}]) : "[#{native_text_item("recovered")}]"
      body = native_turn_body(output)
      if attempts > 1
        context.response.content_type = "text/event-stream"
        context.response.print("data: {\"type\":\"response.completed\",\"response\":#{body}}\n\n")
      else
        context.response.content_type = "application/json"
        context.response.print(body)
      end
    end
    raise "localhost required" unless server
    begin
      model = native_public_model(server.base_url)
      request = NRC::Request::CompletionRequest.new(chat_history: [NRC::Message.user("q")])
      unary = model.completion(request).tool_calls.first
      unary.function.arguments_value.should eq(JSON.parse("{}"))
      unary.function.invalid_arguments.should eq("{not json")
      tool = NRC::ToolDefinition.new("lookup", "lookup", JSON.parse(%({"type":"object"})))
      result = native_runner_result(Crig::AgentRunner.new(model).max_turns(2).static_tools([tool]))
      result.output.should eq("recovered")
      history = result.messages.should_not be_nil
      call = history.flat_map(&.content.to_a).compact_map { |content| content.as?(NRC::AssistantContent).try(&.tool_call) }.first
      call.function.invalid_arguments.should eq(unary.function.invalid_arguments)
      results = history.flat_map(&.content.to_a).compact_map { |content| content.as?(NRC::UserContent).try(&.tool_result) }
      feedback = results.first.content.first.text.should_not be_nil
      feedback.text.should eq("The arguments for tool `lookup` are not a JSON object: {not json. Call the tool again with a JSON object as its arguments.")
      results.first.error?.should be_true
      server.requests.size.should eq(3)
    ensure
      server.close
    end
  end
end

require "../../support/native_retry_hook"

describe "native stream interruption and rollback" do
  it "keeps folded origin and canonical peer calls when an invalid call rolls a turn back" do
    attempts = 0
    server = LocalSpecServer.start do |context|
      attempts += 1
      output = if attempts == 1
                 "[#{native_text_item("checking")},{\"type\":\"function_call\",\"id\":\"fc_peer\",\"call_id\":\"peer\",\"name\":\"lookup\",\"arguments\":\"{}\"},{\"type\":\"function_call\",\"id\":\"fc_bad\",\"call_id\":\"bad\",\"name\":\"unknown\",\"arguments\":\"{}\"}]"
               else
                 "[#{native_text_item("recovered")}]"
               end
      context.response.content_type = "text/event-stream"
      if attempts == 1
        JSON.parse(output).as_a.each_with_index do |item, index|
          context.response.print("data: {\"type\":\"response.output_item.done\",\"output_index\":#{index},\"item\":#{item.to_json}}\n\n")
        end
      end
      context.response.print("data: {\"type\":\"response.completed\",\"response\":#{native_turn_body(output)}}\n\n")
    end
    raise "localhost required" unless server
    begin
      tool = NRC::ToolDefinition.new("lookup", "lookup", JSON.parse(%({"type":"object"})))
      runner = Crig::AgentRunner.new(native_public_model(server.base_url)).max_turns(2).static_tools([tool]).max_invalid_tool_call_retries(1).add_hook(NativeRetryHook.new)
      result = native_runner_result(runner)
      history = result.messages.should_not be_nil
      rollback = history.find { |message| message.role.assistant? }.should_not be_nil
      rollback.origin.try(&.model).should eq("gpt-4o")
      rollback.stop.try(&.kind.tool_use?).should be_true
      blocks = rollback.content.to_a.map(&.as(NRC::AssistantContent))
      blocks.map(&.kind.to_s).should eq(%w[Text ToolCall ToolCall])
      blocks.all? { |block| block.native_item.nil? }.should be_true
      results = history.flat_map(&.content.to_a).compact_map { |content| content.as?(NRC::UserContent).try(&.tool_result) }
      results.map(&.call.wire).should eq(%w[peer bad])
      results[0].content[0].text.try(&.text).should eq(Crig::Transcript::TOOL_NOT_EXECUTED_DUE_TO_INVALID_PEER)
      results[1].content[0].text.try(&.text).should eq("call lookup instead")
      results.all?(&.error?).should be_true
      sent = server.requests.last.body
      sent.should_not contain("fc_peer")
      sent.should_not contain("fc_bad")
      result.output.should eq("recovered")
    ensure
      server.close
    end
  end

  it "opens lazily and keeps incomplete text canonical with the fold's origin after transport truncation" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "text/event-stream"
      context.response.print(%(data: {"type":"response.output_text.delta","output_index":0,"content_index":0,"delta":"partial"}\n\n))
    end
    raise "localhost required" unless server
    begin
      stream = native_public_model(server.base_url).stream(NRC::Request::CompletionRequest.new(chat_history: [NRC::Message.user("q")]))
      server.requests.should be_empty
      stream.next_item.try(&.event).try(&.event.start?).should be_true
      stream.next_item.try(&.event).try(&.text).should eq("partial")
      stopped = stream.partial
      stopped.aborted.should eq("the caller stopped reading before the provider ended the reply")
      stopped.choice.all? { |block| block.native_item.nil? }.should be_true
      expect_raises(Crig::ProviderError) do
        while stream.next_item
        end
      end
      partial = stream.partial
      partial.origin.model.should eq("gpt-4o")
      partial.choice.compact_map(&.text).map(&.text).should eq(["partial"])
      partial.choice.all? { |block| block.native_item.nil? }.should be_true
      partial.continued(partial.choice).origin.should eq(partial.origin)
    ensure
      server.close
    end
  end
end
