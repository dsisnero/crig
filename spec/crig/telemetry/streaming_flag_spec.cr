require "../../spec_helper"

# Telemetry records streaming as `gen_ai.request.stream`, not as an operation
# (upstream #2724, `telemetry/mod.rs` + `telemetry/tests.rs`): the delivery
# mode is a field of the one completion span, on a fresh span and on an
# adopted completion parent alike.
private alias SpanBuilder = Crig::Telemetry::SpanBuilder
private alias GenAiOperation = Crig::Telemetry::GenAiOperation

# Metadata for a span declaring `fields` plus the completion-parent marker.
# `completion_parent_span!` also declares the delivery mode, so an adopted
# parent may record it.
private def parent_metadata(fields : Array(String)) : Tracing::Metadata
  names = [Crig::Telemetry::COMPLETION_PARENT_MARKER_FIELD] + fields
  field_set = Tracing::Field::FieldSet.new(
    names.map { |name| Tracing::Field::Field.new(name) }
  )
  Tracing::Metadata.new("agent_chat", "runtime", Tracing::Level::INFO, fields: field_set)
end

# A registry that also captures recorded fields, so an adopted span's
# enrichment is observable while the current span is tracked.
private class ReceiverRegistry < Tracing::Registry
  getter records = [] of Tuple(UInt64, String, String)

  def record(id : Tracing::Core::Span::Id, values : Tracing::Core::Span::Record) : Nil
    visitor = SpanCaptureVisitor.new
    values.values.visit(visitor)
    visitor.pairs.each { |(field, value)| @records << {id.id, field, value} }
  end
end

private def fresh_span(operation : GenAiOperation, & : SpanBuilder -> SpanBuilder) : SpanCaptureSubscriber
  with_span_capture do |_capture|
    yield(SpanBuilder.new("prov", "model", operation)).build
  end
end

describe Crig::Telemetry::SpanBuilder do
  # upstream `equivalence_tests.rs`'s "fresh completion chat" field list: the
  # delivery mode sits in the completion header, beside the system
  # instructions, and before the fields a response fills.
  it "declares the delivery mode on a completion span, in the pinned position" do
    subscriber = with_span_capture do |_capture|
      SpanBuilder.new("prov", "model", GenAiOperation::Chat).build
    end

    declared = subscriber.spans.first[0].metadata.fields.fields.map(&.name)
    declared.should eq([
      "gen_ai.operation.name",
      "gen_ai.provider.name",
      "gen_ai.request.model",
      "gen_ai.system_instructions",
      "gen_ai.request.stream",
      "gen_ai.response.id",
      "gen_ai.response.model",
      "rig.provider_request_id",
      "gen_ai.usage.input_tokens",
      "gen_ai.usage.output_tokens",
      "gen_ai.usage.cache_read.input_tokens",
      "gen_ai.usage.cache_creation.input_tokens",
      "gen_ai.usage.tool_use_prompt_tokens",
      "gen_ai.usage.reasoning_tokens",
      "gen_ai.input.messages",
      "gen_ai.output.messages",
    ])
  end

  # A modality span has a delivery mode neither declared nor recorded: an
  # embedding request is not a streamed or a unary "completion".
  it "neither declares nor records a delivery mode on a modality span" do
    subscriber = with_span_capture do |_capture|
      SpanBuilder.new("prov", "model", GenAiOperation::Embeddings).streaming(true).build
    end

    declared = subscriber.spans.first[0].metadata.fields.fields.map(&.name)
    declared.should_not contain("gen_ai.request.stream")
    subscriber.records.none? { |(_, field, _)| field == "gen_ai.request.stream" }.should be_true
  end

  it "records the stated delivery mode on a fresh completion span" do
    {false => "false", true => "true"}.each do |streaming, reported|
      subscriber = fresh_span(GenAiOperation::Chat) { |builder| builder.streaming(streaming) }

      subscriber.records.should contain({"chat", "gen_ai.request.stream", reported})
    end
  end

  # A completion that states no delivery mode records nothing: silence is not
  # the same fact as `false`, so a caller that never said "unary" is not
  # reported as one.
  it "records no delivery mode when the caller states none" do
    subscriber = fresh_span(GenAiOperation::Chat) { |builder| builder }

    subscriber.records.none? { |(_, field, _)| field == "gen_ai.request.stream" }.should be_true
  end

  it "implies the delivery mode of a deprecated streaming operation" do
    subscriber = fresh_span(GenAiOperation::ChatStreaming) { |builder| builder }

    subscriber.spans.first[0].metadata.name.should eq("chat")
    subscriber.records.should contain({"chat", "gen_ai.request.stream", "true"})
  end

  it "lets the stated mode override the one a deprecated operation implies" do
    subscriber = fresh_span(GenAiOperation::ChatStreaming) { |builder| builder.streaming(false) }

    subscriber.records.should contain({"chat", "gen_ai.request.stream", "false"})
    subscriber.records.should_not contain({"chat", "gen_ai.request.stream", "true"})
  end

  # upstream
  # `tests.rs::adopted_completion_parents_report_the_standard_operation_and_stream_flag`:
  # a runtime's completion parent (an agent's chat span) is adopted by the
  # provider's completion span, so the delivery mode reaches it the same way
  # the operation does. A runtime still naming the deprecated streaming
  # operation reports the standard `chat` operation and the stream flag.
  it "reports the standard operation and stream flag on an adopted parent" do
    [
      {GenAiOperation::Chat, false, "false"},
      {GenAiOperation::Chat, true, "true"},
      {GenAiOperation::ChatStreaming, nil, "true"},
    ].each do |(operation, stated, reported)|
      registry = ReceiverRegistry.new
      parent_id = nil

      Tracing::Subscriber.with_default(registry) do
        parent = Tracing::Span.new(
          parent_metadata(Crig::Telemetry::COMPLETION_PARENT_REQUIRED_FIELDS + [Crig::Telemetry::GEN_AI_REQUEST_STREAM])
        )
        parent_id = parent.id
        parent.in_scope do
          builder = SpanBuilder.new("prov", "model", operation)
          builder = builder.streaming(stated) unless stated.nil?
          builder.build.id.should eq(parent_id)
        end
      end

      records = registry.records.map { |(_id, field, value)| {field, value} }
      records.should contain({"gen_ai.operation.name", "chat"})
      records.should contain({"gen_ai.request.stream", reported})
      registry.records.all? { |(id, _, _)| id == parent_id.not_nil!.id }.should be_true
    end
  end

  # The delivery mode is not one of the required parent fields, so a parent
  # written against the old contract is still adopted — it simply cannot carry
  # a field it never declared (upstream's `Span::record` ignores it).
  it "adopts a parent that declares no delivery mode without recording one" do
    registry = ReceiverRegistry.new
    parent_id = nil

    Tracing::Subscriber.with_default(registry) do
      parent = Tracing::Span.new(
        parent_metadata(Crig::Telemetry::COMPLETION_PARENT_REQUIRED_FIELDS)
      )
      parent_id = parent.id
      parent.in_scope do
        SpanBuilder.new("prov", "model", GenAiOperation::Chat).streaming(true).build
          .id.should eq(parent_id)
      end
    end

    records = registry.records.map { |(_id, field, value)| {field, value} }
    records.should contain({"gen_ai.operation.name", "chat"})
    records.none? { |(field, _)| field == "gen_ai.request.stream" }.should be_true
  end
end
