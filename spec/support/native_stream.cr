require "../spec_helper"

# A scripted native reply for specs: the core `Item(StreamEvent)` items a wire
# would have written, folded by the same indexed fold a real reply uses, and the
# provider end the reply states. It satisfies the only contract the agent's
# streamed driver reads (`next_item`, `partial`, `finish`).
class SpecNativeReply
  alias Item = Crig::Streaming::Item(Crig::Streaming::StreamEvent)
  alias Event = Crig::Streaming::StreamEvent
  alias Response = Crig::Completion::CompletionResponse(JSON::Any)

  getter items : Array(Item)

  def initialize(
    @items : Array(Item),
    @finish : Crig::Operation::Finish = Crig::Operation::Finish.new,
    @provider : String = "mock",
    @raw : JSON::Any = JSON.parse("{}"),
    @request_id : String? = nil,
  )
    @fold = Crig::Operation::Turn.relayed(@provider)
    @position = 0
  end

  # The next item, or nil once the reply ended. Each item is folded as it is
  # taken, as the real stream folds it.
  def next_item : Item?
    if item = @items[@position]?
      @position += 1
      if event = item.event
        @fold.absorb(event)
      end
      item
    end
  end

  # What the reply folded so far, with no provider end: the partial turn a
  # recovery decision is built from.
  def partial : Response
    @fold.partial(nil, reply)
  end

  # Read the rest and fold the response the provider's end states.
  def finish : Response
    while next_item
    end
    @fold.finish(@finish, reply)
  end

  private def reply : Crig::Wire::Reply
    Crig::Wire::Reply.new(provider: @provider, raw: @raw, provider_request_id: @request_id)
  end
end

# The vocabulary a scripted native reply is written in, kept close to the
# events a decoder writes.
module SpecNative
  alias Event = Crig::Streaming::StreamEvent
  alias Item = Crig::Streaming::Item(Crig::Streaming::StreamEvent)
  alias Part = Crig::Streaming::Part
  alias PartKind = Crig::Streaming::PartKind
  alias Content = Crig::Completion::AssistantContent
  alias Usage = Crig::Completion::Usage

  def self.part(index : Int32) : Part
    Part.of(index)
  end

  def self.item(event : Event) : Item
    Item.event(event)
  end

  def self.unknown(payload : JSON::Any) : Item
    Item.unknown(Crig::Streaming::UnknownPayload.new(payload))
  end

  # The items a choice writes, as `events_of` writes a recorded response: one
  # start, its fragment, and its end per part, in the choice's order.
  def self.items(choice : Array(Content), provider : String = "mock") : Array(Item)
    turn = Crig::Operation::Turn.new(provider)
    written = Crig::Operation::Turn::Items.new
    choice.each { |content| turn.write_content(written, content) }
    written.to_a
  end

  # A reply streaming `choice` and ending with `finish`.
  def self.reply(
    choice : Array(Content) = [] of Content,
    usage : Usage = Usage.new,
    response_id : String? = nil,
    provider : String = "mock",
    model : String? = nil,
    finish_reason : Crig::Completion::FinishReason? = nil,
    events : Array(Item)? = nil,
    raw : JSON::Any = JSON.parse("{}"),
    request_id : String? = nil,
  ) : SpecNativeReply
    SpecNativeReply.new(
      events || items(choice, provider),
      Crig::Operation::Finish.new(usage: usage, response_id: response_id, model: model, reason: finish_reason),
      provider,
      raw,
      request_id,
    )
  end

  # A reply streaming one text part.
  def self.text_reply(
    text : String,
    usage : Usage = Usage.new,
    response_id : String? = nil,
    provider : String = "mock",
    model : String? = nil,
    finish_reason : Crig::Completion::FinishReason? = nil,
    raw : JSON::Any = JSON.parse("{}"),
    request_id : String? = nil,
  ) : SpecNativeReply
    reply([Content.text(text)], usage, response_id, provider, model, finish_reason, raw: raw, request_id: request_id)
  end

  # A reply streaming the events in order.
  def self.event_reply(
    events : Array(Item),
    usage : Usage = Usage.new,
    response_id : String? = nil,
    provider : String = "mock",
    model : String? = nil,
    finish_reason : Crig::Completion::FinishReason? = nil,
    raw : JSON::Any = JSON.parse("{}"),
    request_id : String? = nil,
  ) : SpecNativeReply
    reply(usage: usage, response_id: response_id, provider: provider, model: model,
      finish_reason: finish_reason, events: events, raw: raw, request_id: request_id)
  end

  # The text fragments a native reply streamed, read to its end.
  def self.streamed_texts(stream) : Array(String)
    texts = [] of String
    while item = stream.next_item
      if event = item.event
        texts << event.text.not_nil! if event.event.text?
      end
    end
    texts
  end

  # -- Reading what a run's stream carried -------------------------------------

  # The provider events among a run's items.
  def self.events(items) : Array(Event)
    items.compact_map { |item| item.as?(Item).try(&.event) }
  end

  # The text fragments a run streamed, in order.
  def self.texts(items) : Array(String)
    events(items).compact_map { |event| event.text if event.event.text? }
  end

  # The reasoning fragments a run streamed, in order.
  def self.reasoning(items) : Array(String)
    events(items).compact_map { |event| event.text if event.event.reasoning? }
  end

  # The argument fragments a run streamed, in order.
  def self.arguments(items) : Array(String)
    events(items).compact_map { |event| event.json if event.event.arguments? }
  end

  # The calls a run streamed as their parts ended, in order.
  def self.calls(items) : Array(Crig::Completion::ToolCall)
    events(items).compact_map { |event| event.content.try(&.tool_call) if event.event.end? }
  end

  # The unmodeled payloads a run forwarded, in order.
  def self.unknowns(items) : Array(JSON::Any)
    items.compact_map { |item| item.as?(Item).try(&.unknown).try(&.value) }
  end

  # The tool name a streamed call's start reported, by part.
  def self.start_names(items) : Array(String)
    events(items).compact_map { |event| event.tool_name.try(&.to_s) if event.event.start? && event.part_kind.try(&.tool_call?) }
  end
end
