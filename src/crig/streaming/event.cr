require "json"

module Crig
  # The v0.43 completion-stream vocabulary (upstream #2419, #2617, #2626):
  # one event sequence a reply arrives as, the unmodeled payloads a decoder
  # does not name, and the recorded transcript that checks a serialized
  # sequence back into the order the writer could have produced. An item also
  # reads back from its serialized form on its own, unchecked, so a client can
  # decode a relayed stream as it arrives (upstream #2723).
  module Streaming
    # Unmodeled JSON payload with content-redacted `inspect` output.
    # Serialization preserves the payload; `value` exposes it explicitly.
    struct UnknownPayload
      getter value : JSON::Any

      def initialize(@value : JSON::Any)
      end

      def self.new(pull : JSON::PullParser) : self
        new(JSON::Any.new(pull))
      end

      def self.from_json(string : String) : self
        new(JSON.parse(string))
      end

      def to_json(json : JSON::Builder) : Nil
        @value.to_json(json)
      end

      # Reports the serialized size without exposing payload content.
      def inspect(io : IO) : Nil
        bytes = @value.to_json.bytesize
        io << "UnknownPayload(" << bytes << " bytes redacted)"
      end

      def ==(other : self) : Bool
        @value == other.@value
      end

      def hash(hasher)
        @value.hash(hasher)
      end
    end

    # A part's position in the response's `choice`. Only the writer
    # constructs one, through `for_writer`; the field is opaque to every
    # consumer (upstream keeps the constructor crate-private, which Crystal
    # cannot express — the door is the recorded divergence).
    struct Part
      getter index : Int32

      # The crate's own door: the writer assigns each opened part its
      # position, and a serialized part reads back through it (upstream keeps
      # `Part::new` crate-private).
      def self.of(index : Int32) : self
        new(index)
      end

      private def initialize(@index : Int32)
      end

      def self.new(pull : JSON::PullParser) : self
        new(pull.read_int.to_i)
      end

      def to_json(json : JSON::Builder) : Nil
        @index.to_json(json)
      end

      def ==(other : self) : Bool
        @index == other.@index
      end

      def hash(hasher)
        @index.hash(hasher)
      end
    end

    # What kind of part a `StreamEvent` start opened.
    enum PartKind
      Text
      Reasoning
      ToolCall
      Image
      Opaque
    end

    # One event of a completion stream: a part starts, grows, or ends with
    # the content it finalized.
    struct StreamEvent
      enum Kind
        Start
        Text
        Reasoning
        Arguments
        End
      end

      getter event : Kind
      getter part : Part
      # The kind a `Start` opened.
      getter part_kind : PartKind?
      # The first tool name the writer learned, carried on its start.
      getter tool_name : Completion::ToolName?
      getter text : String?
      getter json : String?
      getter content : Completion::AssistantContent?

      def initialize(
        @event : Kind,
        @part : Part,
        @part_kind : PartKind? = nil,
        @text : String? = nil,
        @json : String? = nil,
        @content : Completion::AssistantContent? = nil,
        @tool_name : Completion::ToolName? = nil,
      )
      end

      def self.start(part : Part, kind : PartKind, name : Completion::ToolName | String? = nil) : self
        new(Kind::Start, part, part_kind: kind, tool_name: name.try { |value| Completion::ToolName.from(value) })
      end

      def self.text(part : Part, text : String) : self
        new(Kind::Text, part, text: text)
      end

      def self.reasoning(part : Part, text : String) : self
        new(Kind::Reasoning, part, text: text)
      end

      def self.arguments(part : Part, json : String) : self
        new(Kind::Arguments, part, json: json)
      end

      def self.ended(part : Part, content : Completion::AssistantContent) : self
        new(Kind::End, part, content: content)
      end

      # The event variant name. Rust also calls the start's tool field `name`;
      # Crystal uses tool_name for that field because both are getter methods.
      def name : String
        @event.to_s
      end

      # A serialized event reads back on its own, without the order it sits in
      # being checked: that is `Transcript`'s business, not a single event's
      # (upstream's `Deserialize for StreamEvent`, #2723).
      def self.new(pull : JSON::PullParser) : self
        from_value(JSON::Any.new(pull))
      end

      def self.from_json(string : String) : self
        from_value(JSON.parse(string))
      end

      private def self.from_value(value : JSON::Any) : self
        object = value.as_h? || raise SequenceError.shape("event value is not an object")
        event = object["event"]?.try(&.as_s?) || raise SequenceError.shape("event requires an `event` tag")
        raw_part = object["part"]?.try(&.as_i?)
        raise SequenceError.shape("event requires a part") if raw_part.nil? || raw_part < 0
        part = Part.of(raw_part.to_i)
        case event
        when "start"
          start(part, part_kind(object["kind"]?.try(&.as_s?)), object["name"]?.try(&.as_s?))
        when "text"
          text(part, required_string(object, "text"))
        when "reasoning"
          reasoning(part, required_string(object, "text"))
        when "arguments"
          arguments(part, required_string(object, "json"))
        when "end"
          content = object["content"]? || raise SequenceError.shape("end event is missing its content")
          ended(part, Completion::AssistantContent.from_json(content.to_json))
        else
          raise SequenceError.shape("unknown event tag: #{event}")
        end
      end

      private def self.required_string(object : Hash(String, JSON::Any), field : String) : String
        object[field]?.try(&.as_s?) || raise SequenceError.shape("event is missing its `#{field}`")
      end

      private def self.part_kind(value : String?) : PartKind
        case value
        when "text"      then PartKind::Text
        when "reasoning" then PartKind::Reasoning
        when "tool_call" then PartKind::ToolCall
        when "image"     then PartKind::Image
        when "opaque"    then PartKind::Opaque
        else
          raise SequenceError.shape("unknown part kind: #{value.inspect}")
        end
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "event", @event.to_s.underscore
          json.field "part", @part.index
          case @event
          in .start?
            kind = @part_kind || raise SequenceError.shape("start event is missing its part kind")
            json.field "kind", kind.to_s.underscore
            json.field "name", @tool_name if @tool_name
          in .text?, .reasoning?
            json.field "text", @text
          in .arguments?
            json.field "json", @json
          in .end?
            content = @content || raise SequenceError.shape("end event is missing its content")
            json.field "content" do
              content.to_json(json)
            end
          end
        end
      end

      def ==(other : self) : Bool
        @event == other.@event && @part == other.@part && @tool_name == other.@tool_name &&
          @part_kind == other.@part_kind && @text == other.@text &&
          @json == other.@json && @content == other.@content
      end

      def hash(hasher)
        @event.hash(hasher)
        @tool_name.hash(hasher)
        @part.hash(hasher)
        @part_kind.hash(hasher)
        @text.hash(hasher)
        @json.hash(hasher)
        @content.hash(hasher)
      end
    end

    # One item of a stream: an event of the operation, or a payload the
    # provider sent that the decoder does not model. An unmodeled payload
    # always reaches the consumer.
    struct Item(E)
      enum Kind
        Event
        Unknown
      end

      getter kind : Kind
      getter event : E?
      getter unknown : UnknownPayload?

      def initialize(@kind : Kind, @event : E? = nil, @unknown : UnknownPayload? = nil)
      end

      def self.event(event : E) : self
        new(Kind::Event, event, nil)
      end

      def self.unknown(payload : UnknownPayload) : self
        new(Kind::Unknown, nil, payload)
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          case @kind
          in .event?
            json.field "item", "event"
            json.field "value" do
              event = @event || raise SequenceError.shape("stream item is missing its event")
              event.to_json(json)
            end
          in .unknown?
            json.field "item", "unknown"
            json.field "value" do
              payload = @unknown || raise SequenceError.shape("stream item is missing its payload")
              payload.to_json(json)
            end
          end
        end
      end

      # A serialized item reads back on its own, unchecked (upstream's
      # `Deserialize for Item`, #2723): a client decoding a relayed stream gets
      # one item per line, and `Transcript.parse` is what checks the order.
      def self.new(pull : JSON::PullParser) : self
        from_value(JSON::Any.new(pull))
      end

      def self.from_json(string : String) : self
        from_value(JSON.parse(string))
      end

      private def self.from_value(value : JSON::Any) : self
        object = value.as_h? || raise SequenceError.shape("item is not an object")
        tag = object["item"]?.try(&.as_s?) || raise SequenceError.shape("item requires an `item` tag")
        # The value is mandatory for both arms, as upstream's serde derive makes
        # it: a stated `null` is a payload, an absent one is a malformed item.
        payload = object["value"]? || raise SequenceError.shape("item is missing its value")
        case tag
        when "event"
          event(E.from_json(payload.to_json))
        when "unknown"
          unknown(UnknownPayload.new(payload))
        else
          raise SequenceError.shape("unknown item tag: #{tag}")
        end
      end

      def ==(other : self) : Bool
        @kind == other.@kind && @event == other.@event && @unknown == other.@unknown
      end

      def hash(hasher)
        @kind.hash(hasher)
        @event.hash(hasher)
        @unknown.hash(hasher)
      end
    end

    # Why a serialized event sequence is not one the writer could produce.
    class SequenceError < Exception
      enum Kind
        Shape
        UnknownPart
        EndedTwice
        WrongKind
        Unclosed
      end

      getter kind : Kind
      # The offending item's position, or the unclosed part's index.
      getter index : Int32?

      def initialize(@kind : Kind, @index : Int32? = nil, message : String = "")
        super(message)
      end

      def self.shape(message : String) : self
        new(Kind::Shape, nil, "not a list of stream items: #{message}")
      end

      def self.unknown_part(index : Int) : self
        new(Kind::UnknownPart, index, "item #{index} names a part that has not started")
      end

      def self.ended_twice(index : Int) : self
        new(Kind::EndedTwice, index, "item #{index} touches a part that already ended")
      end

      def self.wrong_kind(index : Int) : self
        new(Kind::WrongKind, index, "item #{index} does not match its part's kind")
      end

      def self.unclosed(part : Int) : self
        new(Kind::Unclosed, part, "part #{part} never ended")
      end
    end

    # A completion stream's items read back from their serialized form, in
    # an order the writer could have produced: each part starts once, at the
    # next position, grows only while open and with its own kind of fragment,
    # and ends once. Unmodeled payloads may come anywhere.
    class Transcript
      getter items : Array(Item(StreamEvent))

      def initialize(@items : Array(Item(StreamEvent)) = [] of Item(StreamEvent))
        @parts = {} of Int32 => {PartKind, Bool}
      end

      # Read a serialized item sequence, refusing one the writer could not
      # have produced. Every part must have ended.
      def self.parse(value : JSON::Any) : self
        transcript = parse_prefix(value)
        transcript.check_closed
        transcript
      end

      # `parse` for a stream that stopped early (an error or a cancellation):
      # parts may still be open at its end.
      def self.parse_prefix(value : JSON::Any) : self
        array = value.as_a? || raise SequenceError.shape("not an array")
        from_items(array.map { |raw| Item(StreamEvent).from_json(raw.to_json) })
      end

      # Append the next item a stream yielded, refusing one the writer could
      # not have produced after the items so far.
      def push(item : Item(StreamEvent)) : Nil
        # `item.event` is a nilable struct: test it by name, never `if event = …`.
        event = item.event
        check_event(event, @items.size) unless event.nil?
        @items << item
      end

      # Items a stream yielded, checked as `push` checks them: a stream that
      # stopped early may leave parts open.
      def self.from_items(items : Array(Item(StreamEvent))) : self
        transcript = new
        items.each { |item| transcript.push(item) }
        transcript
      end

      # The number of items.
      def size : Int32
        @items.size
      end

      # Whether there are no items.
      def empty? : Bool
        @items.empty?
      end

      # The items, in order.
      def into_items : Array(Item(StreamEvent))
        @items
      end

      # The events, in order, without the unmodeled payloads.
      def events : Array(StreamEvent)
        @items.compact_map(&.event)
      end

      def to_json(json : JSON::Builder) : Nil
        json.array do
          @items.each(&.to_json(json))
        end
      end

      def self.new(pull : JSON::PullParser) : self
        parse_prefix(JSON::Any.new(pull))
      end

      def self.from_json(string : String) : self
        parse_prefix(JSON.parse(string))
      end

      def ==(other : self) : Bool
        @items == other.@items
      end

      def hash(hasher)
        @items.hash(hasher)
      end

      protected def check_closed : Nil
        if part = @parts.keys.sort!.find { |index| !@parts[index][1] }
          raise SequenceError.unclosed(part)
        end
      end

      # Validate one event against the parts opened so far.
      private def check_event(event : StreamEvent, position : Int32) : Nil
        index = event.part.index
        kind = opened_kind(event, position, index)
        return if kind.nil?
        entry = @parts[index]?
        raise SequenceError.unknown_part(position) if entry.nil?
        open, ended = entry
        if ended
          raise SequenceError.ended_twice(position)
        elsif open != kind
          raise SequenceError.wrong_kind(position)
        else
          @parts[index] = {open, event.event.end?}
        end
      end

      # The kind a fragment or end carries, or nil when the event is a start
      # (which opens the part instead).
      private def opened_kind(event : StreamEvent, position : Int32, index : Int32) : PartKind?
        case event.event
        in .start?
          raise SequenceError.unknown_part(position) if @parts.has_key?(index)
          kind = event.part_kind || raise SequenceError.shape("start event is missing its part kind")
          if kind.tool_call? != !event.tool_name.nil?
            raise SequenceError.wrong_kind(position)
          end
          @parts[index] = {kind, false}
          nil
        in .text?      then PartKind::Text
        in .reasoning? then PartKind::Reasoning
        in .arguments? then PartKind::ToolCall
        in .end?       then content_part_kind(event)
        end
      end

      private def content_part_kind(event : StreamEvent) : PartKind
        content = event.content || raise SequenceError.shape("end event is missing its content")
        case content.kind
        in .text?      then PartKind::Text
        in .reasoning? then PartKind::Reasoning
        in .tool_call? then PartKind::ToolCall
        in .image?     then PartKind::Image
        in .opaque?    then PartKind::Opaque
        end
      end
    end
  end
end
