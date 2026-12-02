require "../spec_helper"

# Shared captures for the pinned Cohere native and routing originals.
module CohereNative
  alias C = Crig::Completion
  alias W = Crig::Providers::Cohere
  MODEL = "command-a-03-2025"

  def self.request
    C::Request::CompletionRequest.new(chat_history: [C::Message.user("Which dock?")])
  end

  def self.wire(route = W::ChatRoute::Native)
    W::CohereConfig.new("key").completion(MODEL).with_route(route)
  end

  def self.tool(name = "lookup")
    C::ToolDefinition.new(name, "looks things up", JSON.parse(%({"type":"object","properties":{"q":{"type":"string"}}})))
  end

  def self.sent(request = self.request, route = W::ChatRoute::Native, mode = Crig::Wire::Mode::Unary)
    wire = self.wire(route)
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    payload = wire.encode(prepared, mode)
    {payload.request.resource, JSON.parse(String.new(payload.body.bytes || raise "body"))}
  end

  def self.reply(message = JSON.parse(%({"content":[{"type":"text","text":"Dock Seven."}]})), reason = "COMPLETE", usage = JSON.parse(%({"tokens":{"input_tokens":10,"output_tokens":5}})))
    JSON.parse({"id" => "resp_1", "message" => message, "finish_reason" => reason, "usage" => usage}.to_json)
  end

  def self.decode(frames : Array(JSON::Any), streamed = false, request = self.request, route = W::ChatRoute::Native)
    driver = Crig::Driver::Model.new(wire(route), WireSpecStreamTransport.new(frames.map { |frame| Crig::HttpClient::WireFrame.text(frame.to_json) }))
    streamed ? driver.stream(request).finish : driver.call(request)
  end

  def self.event(kind, index = nil, message = nil)
    fields = {"type" => JSON::Any.new(kind)}
    fields["index"] = JSON::Any.new(index.to_i64) if index
    fields["delta"] = JSON::Any.new({"message" => message}) if message
    JSON::Any.new(fields)
  end

  def self.stream(events, reason = "COMPLETE")
    [JSON.parse(%({"type":"message-start","id":"resp_1"}))] + events + [JSON.parse({"type" => "message-end", "delta" => {"finish_reason" => reason, "usage" => {"tokens" => {"input_tokens" => 10, "output_tokens" => 5}}}}.to_json)]
  end
end
