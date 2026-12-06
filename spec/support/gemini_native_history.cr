module GeminiNativeHistory
  alias C = Crig::Completion

  def self.wire(model = "gemini-3-flash-preview")
    Crig::Providers::Gemini::GeminiConfig.new("k").completion(model)
  end

  def self.chunk(parts : Array(JSON::Any), finish : String? = nil, extra = JSON.parse("{}"))
    candidate = JSON.parse({"content" => {"role" => "model", "parts" => parts}}.to_json).as_h
    candidate.merge!(extra.as_h)
    candidate["finishReason"] = JSON::Any.new(finish) if finish
    JSON::Any.new({"candidates" => JSON::Any.new([JSON::Any.new(candidate)])})
  end

  def self.decode(frames : Array(JSON::Any), streamed = false, model = "gemini-3-flash-preview", accept_unknown = false)
    transport = WireSpecStreamTransport.new(frames.map { |frame| Crig::HttpClient::WireFrame.text(frame.to_json) })
    driver = Crig::Driver::Model.new(wire(model), transport)
    request = C::Request::CompletionRequest.new(chat_history: [C::Message.user("q")], accept_unknown_finish_reasons: accept_unknown)
    streamed ? driver.stream(request).finish : driver.call(request)
  end

  # The same reply, from bodies exactly as their wire states them: an offset or
  # a counter past the signed range is a number `JSON::Any` cannot hold, so the
  # frame is fed as its raw bytes.
  def self.decode_raw(bodies : Array(String), streamed = false, model = "gemini-3-flash-preview", accept_unknown = false)
    transport = WireSpecStreamTransport.new(bodies.map { |body| Crig::HttpClient::WireFrame.text(body) })
    driver = Crig::Driver::Model.new(wire(model), transport)
    request = C::Request::CompletionRequest.new(chat_history: [C::Message.user("q")], accept_unknown_finish_reasons: accept_unknown)
    streamed ? driver.stream(request).finish : driver.call(request)
  end

  def self.replayed(response, model = "gemini-3-flash-preview")
    turn = response.message || raise "turn"
    calls = response.choice.compact_map(&.tool_call)
    history = [C::Message.user("q"), turn]
    if calls.empty?
      history << C::Message.user("next")
    else
      results = calls.map { |call| C::UserContent.new(C::UserContent::Kind::ToolResult, tool_result: call.result([C::ToolResultContent.text("ok")])) }
      history << C::Message.user(results)
    end
    tools = calls.map { |call| C::ToolDefinition.new(call.function.name, "tool", JSON.parse(%({"type":"object"}))) }
    request = C::Request::CompletionRequest.new(chat_history: history, tools: tools)
    wire = wire(model)
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
  end
end
