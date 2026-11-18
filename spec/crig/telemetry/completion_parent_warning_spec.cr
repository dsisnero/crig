require "../../spec_helper"

private alias SpanBuilder = Crig::Telemetry::SpanBuilder
private alias GenAiOperation = Crig::Telemetry::GenAiOperation

# Metadata for a span declaring `fields` plus the completion-parent marker.
private def completion_parent_metadata(fields : Array(String)) : Tracing::Metadata
  names = [Crig::Telemetry::COMPLETION_PARENT_MARKER_FIELD] + fields
  field_set = Tracing::Field::FieldSet.new(
    names.map { |name| Tracing::Field::Field.new(name) }
  )
  Tracing::Metadata.new("parent", "application", Tracing::Level::INFO, fields: field_set)
end

# A registry that also keeps the events dispatched under it, so a cell can see
# the near-miss warning while the current span is tracked.
private class WarningRegistry < Tracing::Registry
  getter events = [] of Tracing::Core::Event

  def event(event : Tracing::Core::Event) : Nil
    @events << event
  end

  def warnings : Array(Tracing::Core::Event)
    @events.select { |event| event.metadata.name == "incomplete completion-parent span" }
  end
end

# The values an event carried, stringified.
private def warning_fields(event : Tracing::Core::Event) : Hash(String, String)
  visitor = SpanCaptureVisitor.new
  event.values.visit(visitor)
  visitor.pairs.to_h
end

describe Crig::Telemetry::SpanBuilder do
  it "warns once when a marker span misses a required field" do
    Crig::Telemetry.reset_near_miss_warnings
    registry = WarningRegistry.new

    fresh_ids = [] of Tracing::Core::Span::Id?
    marker_id = nil
    Tracing::Subscriber.with_default(registry) do
      marker = Tracing::Span.new(
        completion_parent_metadata(["gen_ai.operation.name", "gen_ai.provider.name"])
      )
      marker_id = marker.id
      marker.in_scope do
        2.times do
          fresh_ids << SpanBuilder.new("openai", "gpt-5", GenAiOperation::Chat).build.id
        end
      end
    end

    # The incomplete marker is not adopted: each build opens a fresh span.
    fresh_ids.each { |id| id.should_not eq(marker_id) }

    warnings = registry.warnings
    warnings.size.should eq(1)
    fields = warning_fields(warnings.first)
    fields["marker"].should eq(Crig::Telemetry::COMPLETION_PARENT_MARKER_FIELD)
    fields["missing_fields"].should contain("gen_ai.request.model")
  end

  it "does not warn for a conforming parent or an unrelated ambient span" do
    Crig::Telemetry.reset_near_miss_warnings
    registry = WarningRegistry.new

    Tracing::Subscriber.with_default(registry) do
      conforming = Tracing::Span.new(
        completion_parent_metadata(Crig::Telemetry::COMPLETION_PARENT_REQUIRED_FIELDS)
      )
      conforming.in_scope do
        SpanBuilder.new("openai", "gpt-5", GenAiOperation::Chat).build
      end

      ambient = Tracing::Span.new(
        Tracing::Metadata.new("ambient", "application", Tracing::Level::INFO)
      )
      ambient.in_scope do
        SpanBuilder.new("openai", "gpt-5", GenAiOperation::Chat).build
      end
    end

    registry.warnings.should be_empty
  end

  # upstream `modality_span_under_a_near_miss_parent_neither_warns_nor_adopts`:
  # only a completion adopts a parent, so a modality span under an incomplete
  # marker is fresh — and says nothing about the marker it ignored.
  it "opens a modality span fresh under a near-miss parent, without a warning" do
    Crig::Telemetry.reset_near_miss_warnings
    registry = WarningRegistry.new

    modality_id = nil
    marker_id = nil
    Tracing::Subscriber.with_default(registry) do
      near_miss = Tracing::Span.new(
        completion_parent_metadata(["gen_ai.operation.name"])
      )
      marker_id = near_miss.id
      near_miss.in_scope do
        modality_id = SpanBuilder.new("openai", "text-embedding-3", GenAiOperation::Embeddings).build.id
      end
    end

    modality_id.should_not eq(marker_id)
    registry.warnings.should be_empty
  end
end
