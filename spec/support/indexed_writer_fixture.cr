module IndexedWriterFixture
  alias Writer = Crig::Wire::Out(Crig::Operation::Completion, Crig::Streaming::StreamEvent, Crig::Operation::Finish, Crig::Operation::Turn)
  alias Shared = Crig::Wire::Shared(Crig::Operation::Completion, Crig::Streaming::StreamEvent, Crig::Operation::Finish, Crig::Operation::Turn)

  def self.reply
    Crig::Wire::Reply.new(provider: "openai", raw: JSON.parse("{}"))
  end

  def self.shared(wire : Bool = true, call_id_slot : String? = "/call_id")
    origin = Crig::Completion::Origin.new("openai.responses", "openai", "gpt-4o")
    Shared.new(Crig::Operation::Turn.new(origin, wire: wire, call_id_slot: call_id_slot))
  end

  def self.take(shared : Shared)
    events = [] of Crig::Streaming::StreamEvent
    while item = shared.items.shift?
      event = item.event || raise "expected event"
      shared.fold.absorb(event)
      events << event
    end
    events
  end

  def self.finish(shared : Shared)
    take(shared)
    shared.fold.finish(shared.end_value || Crig::Operation::Finish.new, reply)
  end
end
