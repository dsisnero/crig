require "json"
require "tracing"

# Every span and event a test's body produced (upstream
# `test_utils::TraceCapture`, #2502): a host installs it, runs the body, and
# reads what the tracing stack saw.
#
# Field values are JSON: strings and rendered values are strings, integers are
# numbers and booleans are booleans. A clone (the same object here) keeps one
# record, so the spec keeps the capture and installs its `#dispatch`.
class TraceCapture
  # One span as the capture saw it.
  class CapturedSpan
    # The span's id, unique while the span is open.
    getter id : UInt64
    # The span's metadata, which names it and declares its fields.
    getter metadata : Tracing::Core::Metadata
    # The parent span's id, when it had one.
    getter parent : UInt64?
    # The parent span's name, when it had one.
    getter parent_name : String?
    # The values given when the span was created.
    getter initial : Hash(String, JSON::Any)
    # Every value recorded later, in order, repeats included.
    getter recorded : Array(Tuple(String, JSON::Any))
    # The ids this span follows from.
    getter follows_from : Array(UInt64)

    def initialize(
      @id : UInt64,
      @metadata : Tracing::Core::Metadata,
      @parent : UInt64?,
      @parent_name : String?,
      @initial : Hash(String, JSON::Any),
    )
      @recorded = [] of Tuple(String, JSON::Any)
      @follows_from = [] of UInt64
    end

    # The span's name.
    def name : String
      @metadata.name
    end

    # The span's target.
    def target : String
      @metadata.target
    end

    # Every field the span declares, in declaration order.
    def declared : Array(String)
      @metadata.fields.fields.map(&.name)
    end

    # The latest value of `field`: its last recording, else its initial value.
    def value(field : String) : JSON::Any?
      recorded.reverse_each do |(name, value)|
        return value if name == field
      end
      initial[field]?
    end

    # `#value` as text: a string as it is, anything else as JSON.
    def text(field : String) : String?
      value(field).try { |held| TraceCapture.text(held) }
    end

    # The latest value of `field` when it is an unsigned integer.
    def u64(field : String) : UInt64?
      value(field).try(&.as_i64?).try(&.to_u64)
    end

    # Every value of `field` recorded after creation, in order, as text.
    def recorded_texts(field : String) : Array(String)
      recorded.select { |(name, _)| name == field }.map { |(_, value)| TraceCapture.text(value) }
    end

    # How many times `field` was recorded after creation.
    def record_count(field : String) : Int32
      recorded.count { |(name, _)| name == field }
    end

    # The initial values with every later recording applied in order.
    def values : Hash(String, JSON::Any)
      merged = initial.dup
      recorded.each { |(name, value)| merged[name] = value }
      merged
    end

    # The span without its id, which differs between runs: name, target,
    # parent name, declared fields and `#values`.
    def summary : JSON::Any
      JSON.parse(
        JSON.build do |json|
          json.object do
            json.field "name", name
            json.field "target", target
            json.field "parent", @parent_name
            json.field "fields" { json.array { declared.each { |field| json.string(field) } } }
            json.field "values" do
              json.object do
                values.each do |name, value|
                  json.field(name) { value.to_json(json) }
                end
              end
            end
          end
        end
      )
    end
  end

  # One event as the capture saw it.
  class CapturedEvent
    # The event's level.
    getter level : Tracing::Level
    # The event's target.
    getter target : String
    # The event's name, which the port's facade uses for its message.
    getter name : String
    # The event's fields, a `message` field when one was stated.
    getter fields : Hash(String, JSON::Any)

    def initialize(
      @level : Tracing::Level,
      @target : String,
      @name : String,
      @fields : Hash(String, JSON::Any),
    )
    end

    # The event's message: a stated `message` field, else the event's name.
    def message : String
      @fields["message"]?.try { |held| TraceCapture.text(held) } || @name
    end
  end

  # The subscriber records with, installed as the default dispatch.
  getter subscriber : CaptureSubscriber

  def initialize
    @subscriber = CaptureSubscriber.new
  end

  # Every span seen so far, in creation order.
  def spans : Array(CapturedSpan)
    @subscriber.captured_spans
  end

  # Every event seen so far, in order.
  def events : Array(CapturedEvent)
    @subscriber.captured_events
  end

  # The last span opened so far.
  def last_span : CapturedSpan?
    spans.last?
  end

  # Every value `field` took on any span, at creation or later, span by span in
  # creation order.
  def values_of(field : String) : Array(JSON::Any)
    spans.flat_map do |span|
      values = [] of JSON::Any
      if initial = span.initial[field]?
        values << initial
      end
      span.recorded.each { |(name, value)| values << value if name == field }
      values
    end
  end

  # The events at WARN, in order, each as its message followed by
  # ` name=value` for every other field.
  def warnings : Array(String)
    events.select { |event| event.level == Tracing::Level::WARN }.map do |event|
      rendered = event.message
      event.fields.each do |(name, value)|
        next if name == "message"

        rendered += " #{name}=#{TraceCapture.text(value)}"
      end
      rendered
    end
  end

  # Forgets every span and event seen so far.
  def clear : Nil
    @subscriber.captured_spans.clear
    @subscriber.captured_events.clear
  end

  # Runs the block with this capture installed as the default dispatch.
  def use(&)
    Tracing::Core::Dispatch.with_default(Tracing::Core::Dispatch.new(@subscriber)) do
      yield
    end
  end

  # A value as text: a string as it is, anything else as JSON.
  def self.text(value : JSON::Any) : String
    value.as_s? || value.to_json
  end

  # The subscriber half: it keeps the spans and events the capture reads.
  class CaptureSubscriber < Tracing::MockSubscriber
    # The spans this capture saw, in creation order. (`MockSubscriber` keeps its
    # own attribute list under `spans`, so this one is named for what it holds.)
    getter captured_spans = [] of CapturedSpan
    # The events this capture saw, in order.
    getter captured_events = [] of CapturedEvent

    # The entered-but-not-exited spans, which is the contextual parent.
    @open = [] of UInt64

    def new_span(attrs : Tracing::Core::Span::Attributes) : Tracing::Core::Span::Id
      id = super
      metadata = attrs.metadata
      parent_id = @open.last?
      span = CapturedSpan.new(
        id.id,
        metadata,
        parent_id,
        parent_id.try { |parent| span_by_id(parent).try(&.name) },
        {} of String => JSON::Any,
      )
      attrs.values.visit(ValuesVisitor.new(span.initial))
      captured_spans << span
      id
    end

    def record(id : Tracing::Core::Span::Id, values : Tracing::Core::Span::Record) : Nil
      span = span_by_id(id.id)
      return unless span

      fields = {} of String => JSON::Any
      values.values.visit(ValuesVisitor.new(fields))
      fields.each { |name, value| span.recorded << {name, value} }
    end

    def enter(id : Tracing::Core::Span::Id) : Nil
      super
      @open << id.id
    end

    def exit(id : Tracing::Core::Span::Id) : Nil
      super
      index = @open.rindex(id.id)
      @open.delete_at(index) if index
    end

    def record_follows_from(span : Tracing::Core::Span::Id, follows : Tracing::Core::Span::Id) : Nil
      span_by_id(span.id).try { |held| held.follows_from << follows.id }
    end

    # The current span, which is what a completion-parent adoption reads. The
    # stack is per capture rather than per fiber, which is enough for a
    # single-fiber spec body.
    def current_span : Tracing::Core::Span::Current
      return Tracing::Core::Span::Current.none if @open.empty?

      id = @open.last
      span = span_by_id(id)
      return Tracing::Core::Span::Current.none unless span

      Tracing::Core::Span::Current.current(Tracing::Core::Span::Id.from_u64(id), span.metadata)
    end

    def event(event : Tracing::Core::Event) : Nil
      fields = {} of String => JSON::Any
      event.values.visit(ValuesVisitor.new(fields))
      captured_events << CapturedEvent.new(event.metadata.level, event.metadata.target, event.metadata.name, fields)
    end

    private def span_by_id(id : UInt64) : CapturedSpan?
      captured_spans.reverse_each do |span|
        return span if span.id == id
      end
      nil
    end
  end

  # Visits a field value set into typed JSON.
  private class ValuesVisitor
    include Tracing::Field::Visit

    def initialize(@into : Hash(String, JSON::Any))
    end

    def record_str(field : Tracing::Field::Field, value : String) : Nil
      @into[field.name] = JSON::Any.new(value)
    end

    def record_i64(field : Tracing::Field::Field, value : Int64) : Nil
      @into[field.name] = JSON::Any.new(value)
    end

    def record_u64(field : Tracing::Field::Field, value : UInt64) : Nil
      @into[field.name] = JSON::Any.new(value)
    end

    def record_f64(field : Tracing::Field::Field, value : Float64) : Nil
      @into[field.name] = JSON::Any.new(value)
    end

    def record_bool(field : Tracing::Field::Field, value : Bool) : Nil
      @into[field.name] = JSON::Any.new(value)
    end

    def record_debug(field : Tracing::Field::Field, value) : Nil
      @into[field.name] = JSON::Any.new(value.inspect)
    end

    def record_error(field : Tracing::Field::Field, value : Exception) : Nil
      @into[field.name] = JSON::Any.new(value.message || value.class.name)
    end
  end
end
