require "../spec_helper"
require "tracing"

# Visits a span's field values, stringifying each so a cell can assert what a
# subscriber saw.
class SpanCaptureVisitor
  include Tracing::Field::Visit

  getter pairs = [] of Tuple(String, String)

  def record_debug(field : Tracing::Field::Field, value) : Nil
    @pairs << {field.name, value.to_s}
  end

  def record_i64(field : Tracing::Field::Field, value : Int64) : Nil
    @pairs << {field.name, value.to_s}
  end

  def record_u64(field : Tracing::Field::Field, value : UInt64) : Nil
    @pairs << {field.name, value.to_s}
  end

  def record_f64(field : Tracing::Field::Field, value : Float64) : Nil
    @pairs << {field.name, value.to_s}
  end

  def record_bool(field : Tracing::Field::Field, value : Bool) : Nil
    @pairs << {field.name, value.to_s}
  end

  def record_str(field : Tracing::Field::Field, value : String) : Nil
    @pairs << {field.name, value}
  end

  def record_error(field : Tracing::Field::Field, value : Exception) : Nil
    @pairs << {field.name, value.message.to_s}
  end
end

# Captures every field recorded on a span, keyed by the span's metadata name.
# Creation attributes are available through `spans` (the mock subscriber's).
class SpanCaptureSubscriber < Tracing::MockSubscriber
  getter records = [] of Tuple(String, String, String)

  def record(id : Tracing::Core::Span::Id, values : Tracing::Core::Span::Record) : Nil
    name = span_name(id)
    visitor = SpanCaptureVisitor.new
    values.values.visit(visitor)
    visitor.pairs.each { |(field, value)| @records << {name, field, value} }
  end

  # The name of the span `id` names, or `"?"` when it was not created here.
  def span_name(id : Tracing::Core::Span::Id) : String
    spans.each do |(attributes, span_id)|
      return attributes.metadata.name if span_id == id
    end
    "?"
  end

  # The values a created span's metadata carried.
  def self.initial_values(attributes : Tracing::Core::Span::Attributes) : Hash(String, String)
    visitor = SpanCaptureVisitor.new
    attributes.values.visit(visitor)
    visitor.pairs.to_h
  end
end

# Runs the block with a span-capturing subscriber installed and returns it.
def with_span_capture(&)
  subscriber = SpanCaptureSubscriber.new
  Tracing::Core::Dispatch.with_default(Tracing::Core::Dispatch.new(subscriber)) do
    yield subscriber
  end
  subscriber
end

# Captures recorded fields with the span id they landed on, for adoption cells
# where the current span is tracked by a registry.
class SpanRecordLayer < Tracing::Layer
  getter records = [] of Tuple(UInt64, String, String)

  def on_record(
    id : Tracing::Core::Span::Id,
    values : Tracing::Core::Span::Record,
    _ctx : Tracing::LayerContext,
  ) : Nil
    visitor = SpanCaptureVisitor.new
    values.values.visit(visitor)
    visitor.pairs.each { |(field, value)| @records << {id.id, field, value} }
  end
end
