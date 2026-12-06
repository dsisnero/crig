require "../spec_helper"

module OllamaNative
  alias C = Crig::Completion
  alias W = Crig::Providers::Ollama
  MODEL = "llama3.2"

  def self.request
    C::Request::CompletionRequest.new(chat_history: [C::Message.user("hi")])
  end

  def self.wire(model = MODEL)
    W::OllamaConfig.new.native_completion(model)
  end

  def self.tool(name : String | C::ToolName = "lookup")
    C::ToolDefinition.new(name, "a tool", JSON.parse(%({"type":"object"})))
  end

  def self.sent(request = self.request, wire = self.wire, mode = Crig::Wire::Mode::Unary)
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    payload = wire.encode(prepared, mode)
    JSON.parse(String.new(payload.body.bytes || raise "body"))
  end

  def self.record(message = JSON.parse(%({"role":"assistant","content":""})), model = MODEL)
    JSON.parse({"model" => model, "created_at" => "2026-10-05T00:00:00Z", "message" => message, "done" => false}.to_json)
  end

  def self.done(reason = "stop", model = MODEL)
    value = record(model: model)
    value.as_h.merge!({"done" => JSON::Any.new(true), "done_reason" => JSON::Any.new(reason), "total_duration" => JSON::Any.new(100_i64), "prompt_eval_count" => JSON::Any.new(12_i64), "prompt_eval_cached_count" => JSON::Any.new(4_i64), "eval_count" => JSON::Any.new(7_i64)})
    value
  end

  def self.whole(message = JSON.parse(%({"role":"assistant","content":"answer"})), reason = "stop", model = MODEL)
    value = done(reason, model)
    value.as_h["message"] = message
    value
  end

  def self.decode(records : Array(JSON::Any), streamed = false, model = MODEL)
    driver = Crig::Driver::Model.new(wire(model), WireSpecStreamTransport.new(records.map { |record| Crig::HttpClient::WireFrame.text(record.to_json) }))
    streamed ? driver.stream(request).finish : driver.call(request)
  end

  def self.blocks(response)
    response.choice.compact_map do |block|
      if text = block.text
        {"text", text.text}
      elsif reasoning = block.reasoning
        {"reasoning", reasoning.text}
      end
    end
  end
end

require "./indexed_writer_fixture"

module OllamaNative
  # Capture the public indexed events after each record, before the next arrives.
  def self.events_after(records : Array(JSON::Any))
    shared = IndexedWriterFixture::Shared.new(Crig::Operation::Turn.new(C::Origin.new("ollama.chat", "ollama", MODEL), wire: true, call_id_slot: "/id"))
    decoder = wire.decoder
    seen = [] of Crig::Streaming::StreamEvent
    records.map do |record|
      Crig::Driver.step(decoder, shared, Crig::HttpClient::WireFrame.text(record.to_json))
      seen.concat(IndexedWriterFixture.take(shared))
      seen.dup
    end
  end

  def self.streamed(events)
    text = events.select(&.event.text?).map(&.text).join
    reasoning = events.select(&.event.reasoning?).map(&.text).join
    {text, reasoning}
  end
end
