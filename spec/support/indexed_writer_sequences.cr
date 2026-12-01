require "./indexed_writer_decoder"

module IndexedWriterSequences
  alias Event = Crig::Streaming::StreamEvent
  alias Block = Crig::Operation::Block

  def self.write(&block : IndexedWriterFixture::Writer -> Nil)
    shared = IndexedWriterFixture.shared(wire: false, call_id_slot: nil)
    Crig::Driver.feed(IndexedWriterDecoder.new(&block), shared, [0])
    events = IndexedWriterFixture.take(shared)
    validate(events)
    {events, IndexedWriterFixture.finish(shared)}
  end

  def self.validate(events : Array(Event))
    items = events.map { |event| Crig::Streaming::Item(Event).event(event) }
    Crig::Streaming::Transcript.from_items(items).events.should eq(events)
  end

  def self.shape(events : Array(Event)) : Array(String)
    events.map do |event|
      prefix = event.part.index.to_s
      case event.event
      in .start?     then "#{prefix}:start:#{event.tool_name}"
      in .arguments? then "#{prefix}:args:#{event.json}"
      in .text?      then "#{prefix}:text:#{event.text}"
      in .reasoning? then "#{prefix}:reasoning:#{event.text}"
      in .end?       then "#{prefix}:end"
      end
    end
  end

  def self.streamed_and_final(events : Array(Event), part : Int32) : {String, JSON::Any}
    streamed = events.select { |event| event.event.arguments? && event.part.index == part }.map(&.json).join
    ending = events.find { |event| event.event.end? && event.part.index == part } || raise "call never ended"
    call = ending.content.try(&.tool_call) || raise "expected call end"
    {streamed, call.function.arguments_value}
  end

  def self.fragment(id : String? = nil, name : String? = nil, arguments : String? = nil)
    Crig::Operation::CallFragment.new(id: id, name: name, arguments: arguments)
  end
end
