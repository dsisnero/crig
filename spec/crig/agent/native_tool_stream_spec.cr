require "../../spec_helper"

private alias NTC = Crig::Completion

describe "native tool stream commit and next prepared request" do
  it "streams each argument fragment once and commits the native call before executing it once" do
    attempts = 0
    executions = [] of String
    call = JSON.parse({"type" => "function_call", "id" => "fc_1", "call_id" => "call_1", "name" => "lookup", "arguments" => %({"q":1}), "status" => "completed", "vendor" => "kept"}.to_json)
    server = LocalSpecServer.start do |context|
      attempts += 1
      context.response.content_type = "text/event-stream"
      output = if attempts == 1
                 context.response.print(%(data: {"type":"response.unmodeled","marker":1}\n\n))
                 opened = JSON.parse(call.to_json)
                 opened.as_h["arguments"] = JSON::Any.new("")
                 events = [
                   JSON.parse(%({"type":"response.output_item.added","output_index":0,"item":#{opened.to_json}})),
                   JSON.parse({"type" => "response.function_call_arguments.delta", "output_index" => 0, "delta" => %({"q":)}.to_json),
                   JSON.parse(%({"type":"response.function_call_arguments.delta","output_index":0,"delta":"1}"})),
                   JSON.parse(%({"type":"response.output_item.done","output_index":0,"item":#{call.to_json}})),
                 ]
                 events.each { |event| context.response.print("data: #{event.to_json}\n\n") }
                 [call]
               else
                 [JSON.parse(%({"type":"message","id":"msg_2","role":"assistant","status":"completed","content":[{"type":"output_text","text":"done","annotations":[]}]}))]
               end
      body = JSON.parse(%({"id":"reply_#{attempts}","status":"completed","model":"reported","output":#{output.to_json},"usage":{"output_tokens":1}}))
      context.response.print("data: {\"type\":\"response.completed\",\"response\":#{body.to_json}}\n\n")
    end
    raise "localhost required" unless server
    begin
      model = Crig::Providers::OpenAI::ResponsesCompletionModel.new(Crig::Providers::OpenAI::Client.new("key", server.base_url), "gpt-4o")
      handle = Crig::ToolServerHandle.with_resolver("tools", ->(_name : String, args : String) { executions << args; "found" })
      tool = NTC::ToolDefinition.new("lookup", "lookup", JSON.parse(%({"type":"object"})))
      runner = Crig::AgentRunner.new(model).max_turns(2).static_tools([tool]).tool_server_handle(handle)
      unknown = [] of JSON::Any
      deltas = [] of String
      calls = [] of NTC::ToolCall
      committed = 0
      result = nil.as(Crig::PromptResponse?)
      channel = runner.stream(NTC::Message.user("q"))
      while item = channel.receive?
        case item
        when Crig::StreamUnknown                then unknown << item.payload.value
        when Crig::StreamError                  then raise item.error
        when Crig::StreamToolCallDelta          then deltas << item.arguments
        when Crig::StreamToolCall               then calls << item.call
        when Crig::StreamToolExecutionCommitted then committed += 1
        when Crig::StreamDone                   then result = item.response
        end
      end
      unknown.should eq([JSON.parse(%({"type":"response.unmodeled","marker":1}))])
      deltas.should eq([%({"q":), "1}"])
      calls.size.should eq(1)
      calls.first.native.try(&.item).should eq(call)
      executions.should eq([%({"q":1})])
      committed.should eq(1)
      final = result.should_not be_nil
      final.output.should eq("done")
      history = final.messages.should_not be_nil
      history.select(&.role.assistant?).all? { |turn| turn.origin.try(&.model) == "gpt-4o" }.should be_true
      sent = JSON.parse(server.requests.last.body)["input"].as_a
      sent.should contain(call)
      output = sent.find { |item| item["type"]?.try(&.as_s?) == "function_call_output" }.should_not be_nil
      output["call_id"].as_s.should eq("call_1")
      output["output"].as_s.should eq("found")
    ensure
      server.close
    end
  end
end
