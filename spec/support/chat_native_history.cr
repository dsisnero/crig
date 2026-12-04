# Configured-driver counterparts of pinned wire/chat/history_tests.rs helpers.
module ChatNativeHistory
  alias C = Crig::Completion
  alias O = Crig::Providers::OpenAI

  def self.wire(dialect = O::Wire::Dialects::OPENAI, model = "gpt-4o")
    O::OpenAIConfig.with_key(dialect, "key").chat(model)
  end

  def self.chunk(delta : JSON::Any, finish : String? = nil)
    {"id" => "c", "object" => "chat.completion.chunk", "model" => "m", "choices" => [{"index" => 0, "delta" => delta, "finish_reason" => finish}]}.to_json
  end

  def self.whole(message : JSON::Any, finish : String = "stop")
    {"id" => "c", "object" => "chat.completion", "model" => "m", "choices" => [{"index" => 0, "message" => message, "finish_reason" => finish}]}.to_json
  end

  def self.decode(wire, frames : Array(String), streamed : Bool = false)
    transport = WireSpecStreamTransport.new(frames.map { |frame| Crig::HttpClient::WireFrame.text(frame) })
    driver = Crig::Driver::Model.new(wire, transport)
    request = C::Request::CompletionRequest.new(chat_history: [C::Message.user("q")])
    streamed ? driver.stream(request).finish : driver.call(request)
  end

  def self.events(wire, frames : Array(String))
    transport = WireSpecStreamTransport.new(frames.map { |frame| Crig::HttpClient::WireFrame.text(frame) })
    stream = Crig::Driver::Model.new(wire, transport).stream(C::Request::CompletionRequest.new(chat_history: [C::Message.user("q")]))
    events = [] of Crig::Streaming::StreamEvent
    while item = stream.next_item
      if event = item.event
        events << event
      end
    end
    {stream.finish, events}
  end

  def self.turn(response)
    response.message || raise "assistant turn"
  end

  def self.sent(wire, history : Array(C::Message), params : JSON::Any = JSON.parse("{}"))
    names = history.flat_map do |message|
      message.content.compact_map do |part|
        case part
        in C::AssistantContent then part.tool_call.try(&.function.name)
        in C::UserContent      then part.tool_result.try(&.name)
        end
      end
    end.uniq
    request = C::Request::CompletionRequest.new(chat_history: history + [C::Message.user("next")], tools: names.map { |name| C::ToolDefinition.new(name, "a tool", JSON.parse(%({"type":"object","properties":{}}))) }, additional_params: params)
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
  end

  def self.result(id = "call_1", name = "f", text = "ok")
    call = C::ToolCall.from_wire(id, C::ToolFunction.new(name, JSON.parse("{}")))
    C::Message.user([C::UserContent.new(C::UserContent::Kind::ToolResult, tool_result: call.result([C::ToolResultContent.text(text)]))])
  end

  def self.thinking(text : String)
    JSON.parse({"type" => "thinking", "thinking" => [{"type" => "text", "text" => text}]}.to_json)
  end
end
