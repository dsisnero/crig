# Helpers mirror pinned responses_api/history_tests.rs and use actual driver folds.
module ResponsesNativeHistory
  alias C = Crig::Completion
  alias O = Crig::Providers::OpenAI

  def self.wire
    O::OpenAIConfig.with_key(O::Wire::Dialects::OPENAI, "key").responses("gpt-5.4")
  end

  def self.body(output : JSON::Any)
    JSON.parse(%({"id":"resp_1","object":"response","status":"completed","model":"gpt-5.4","output":#{output.to_json}}))
  end

  def self.decode(events : Array(JSON::Any), partial : Bool = false)
    transport = WireSpecStreamTransport.new(events.map { |event| Crig::HttpClient::WireFrame.text(event.to_json) })
    stream = Crig::Driver::Model.new(wire, transport).stream(C::Request::CompletionRequest.new(chat_history: [C::Message.user("q")]))
    begin
      response = stream.finish
      {response, true}
    rescue error : Crig::ProviderError
      raise error unless partial && error.truncated?
      {stream.partial, false}
    end
  end

  def self.streamed_events(events : Array(JSON::Any))
    transport = WireSpecStreamTransport.new(events.map { |event| Crig::HttpClient::WireFrame.text(event.to_json) })
    stream = Crig::Driver::Model.new(wire, transport).stream(C::Request::CompletionRequest.new(chat_history: [C::Message.user("q")]))
    delivered = [] of Crig::Streaming::StreamEvent
    while item = stream.next_item
      if event = item.event
        delivered << event
      end
    end
    {stream.finish, delivered}
  end

  def self.call_item(index : Int64, name : String, arguments : String, done : Bool = false)
    JSON.parse({"type" => done ? "response.output_item.done" : "response.output_item.added", "output_index" => index, "item" => {"type" => "function_call", "id" => "fc_#{index + 1}", "call_id" => "call_#{index + 1}", "name" => name, "arguments" => arguments}}.to_json)
  end

  def self.argument_delta(index : Int64, delta : String)
    JSON.parse({"type" => "response.function_call_arguments.delta", "output_index" => index, "delta" => delta}.to_json)
  end

  def self.terminal
    JSON.parse(%({"type":"response.completed","response":{"id":"r","status":"completed","output":[]}}))
  end

  def self.call_events(events : Array(Crig::Streaming::StreamEvent))
    events.compact_map do |event|
      index = event.part.index
      case event.event
      in .start?             then event.part_kind.try(&.tool_call?) ? "#{index}:start:#{event.tool_name}" : nil
      in .arguments?         then "#{index}:args:#{event.json}"
      in .end?               then event.content.try(&.tool_call).try { |call| "#{index}:end:#{call.function.arguments_value.to_json}" }
      in .text?, .reasoning? then nil
      end
    end
  end

  def self.whole(output : JSON::Any)
    raw_body(body(output).to_json, "gpt-5.4")
  end

  def self.raw_body(body : String, model : String = "gpt-4o")
    transport = WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(body)])
    wire = O::OpenAIConfig.with_key(O::Wire::Dialects::OPENAI, "key").responses(model)
    Crig::Driver::Model.new(wire, transport).call(C::Request::CompletionRequest.new(chat_history: [C::Message.user("q")]))
  end

  def self.input(response : C::CompletionResponse(JSON::Any), tools : Array(String) = ["f"], params : JSON::Any = JSON.parse("{}"), wire = self.wire, rollback : Bool = false)
    turn = rollback ? C::Message.assistant(response.continued(response.choice.to_a)) : response.message || raise "the reply is a turn"
    results = response.choice.compact_map(&.tool_call).map do |call|
      C::UserContent.new(C::UserContent::Kind::ToolResult, tool_result: call.result([C::ToolResultContent.text("ok")]))
    end
    next_turn = results.empty? ? C::Message.user("next") : C::Message.user(results)
    request = C::Request::CompletionRequest.new(chat_history: [C::Message.user("q"), turn, next_turn], tools: tools.map { |name| C::ToolDefinition.new(name, "A tool", JSON.parse(%({"type":"object"}))) }, additional_params: params)
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    wire.responses_request(prepared, false)["input"].as_a
  end

  def self.reasoning(id : String = "rs_1", cipher : String? = "enc")
    item = JSON.parse(%({"type":"reasoning","id":#{id.to_json},"summary":[{"type":"summary_text","text":"plan"}]}))
    item.as_h["encrypted_content"] = JSON::Any.new(cipher) if cipher
    item
  end

  def self.message(id : String = "msg_1", text : String = "hi")
    JSON.parse(%({"type":"message","id":#{id.to_json},"role":"assistant","status":"completed","content":[{"type":"output_text","text":#{text.to_json},"annotations":[]}]}))
  end

  def self.call
    JSON.parse(%({"type":"function_call","id":"fc_1","call_id":"call_1","name":"f","arguments":"{}","status":"completed"}))
  end

  def self.streamed_call
    JSON.parse(%([
      {"type":"response.output_item.added","output_index":0,"item":{"type":"reasoning","id":"rs_1","summary":[]}},
      {"type":"response.reasoning_summary_text.delta","output_index":0,"summary_index":0,"delta":"plan"},
      {"type":"response.output_item.done","output_index":0,"item":#{reasoning.to_json}},
      {"type":"response.output_item.added","output_index":1,"item":{"type":"function_call","id":"fc_1","call_id":"call_1","name":"f","arguments":""}},
      {"type":"response.function_call_arguments.delta","output_index":1,"delta":"{\\"a\\":"},
      {"type":"response.function_call_arguments.delta","output_index":1,"delta":"1}"},
      {"type":"response.output_item.done","output_index":1,"item":{"type":"function_call","id":"fc_1","call_id":"call_1","name":"f","arguments":"{\\"a\\":1}","status":"completed"}},
      {"type":"response.completed","response":{"id":"resp_1","status":"completed","output":[]}}
    ])).as_a
  end
end
