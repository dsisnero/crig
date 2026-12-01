module MessagesNativeHistory
  alias C = Crig::Completion
  alias A = Crig::Providers::Anthropic

  def self.wire(dialect = A::Wire::Dialects::ANTHROPIC, model = "claude-sonnet-4-6")
    A::AnthropicConfig.with_key(dialect, "k").completion(model)
  end

  def self.whole(content : Array(JSON::Any), reason = "end_turn", extras = JSON.parse("{}"))
    fields = JSON.parse({"type" => "message", "id" => "msg_1", "model" => "reported", "role" => "assistant", "content" => content, "stop_reason" => reason, "usage" => {"input_tokens" => 3, "output_tokens" => 1}}.to_json).as_h
    fields.merge!(extras.as_h)
    JSON::Any.new(fields)
  end

  def self.block(index, item, deltas = [] of JSON::Any)
    frames = [JSON.parse({"type" => "content_block_start", "index" => index, "content_block" => item}.to_json)]
    deltas.each { |delta| frames << JSON.parse({"type" => "content_block_delta", "index" => index, "delta" => delta}.to_json) }
    frames << JSON.parse({"type" => "content_block_stop", "index" => index}.to_json)
  end

  def self.reply(blocks : Array(Array(JSON::Any)), reason = "end_turn")
    start = whole([] of JSON::Any).as_h.dup
    start["content"] = JSON::Any.new([] of JSON::Any)
    [JSON::Any.new({"type" => JSON::Any.new("message_start"), "message" => JSON::Any.new(start)})] + blocks.flatten +
      [JSON.parse({"type" => "message_delta", "delta" => {"stop_reason" => reason}, "usage" => {"output_tokens" => 1}}.to_json)]
  end

  def self.decode(frames : Array(JSON::Any), streamed = true, wire = wire(), request : C::Request::CompletionRequest? = nil)
    transport = WireSpecStreamTransport.new(frames.map { |frame| Crig::HttpClient::WireFrame.text(frame.to_json) })
    model = Crig::Driver::Model.new(wire, transport)
    request ||= C::Request::CompletionRequest.new(chat_history: [C::Message.user("hello")], max_tokens: 32)
    streamed ? model.stream(request).finish : model.call(request)
  end

  def self.sent(response, wire = wire(), next_turn = true)
    turn = response.message || raise "turn"
    calls = response.choice.compact_map(&.tool_call)
    results = calls.map do |call|
      C::UserContent.new(C::UserContent::Kind::ToolResult, tool_result: call.result([C::ToolResultContent.text("ok")]))
    end
    history = [C::Message.user("hello"), turn]
    history << C::Message.user(results) unless results.empty?
    history << C::Message.user("next") if next_turn
    tools = calls.map { |call| C::ToolDefinition.new(call.function.name, "tool", JSON.parse(%({"type":"object"}))) }
    request = C::Request::CompletionRequest.new(chat_history: history, tools: tools, max_tokens: 32)
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
  end
end
