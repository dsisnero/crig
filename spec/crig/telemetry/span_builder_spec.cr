require "../../spec_helper"

# The canonical GenAI span builder (upstream `telemetry::SpanBuilder`, #2390):
# a completion names its operation and adopts a conforming parent span, and
# every operation declares the fields its response fills.
private alias SpanBuilder = Crig::Telemetry::SpanBuilder
private alias GenAiOperation = Crig::Telemetry::GenAiOperation

private def build_captured_span(
  provider : String,
  model : String,
  operation : GenAiOperation,
) : {Tracing::Span, Tracing::Core::Span::Attributes, SpanCaptureSubscriber}
  span = nil
  subscriber = with_span_capture do |_capture|
    span = SpanBuilder.new(provider, model, operation).build
  end
  {span.not_nil!, subscriber.spans.first[0], subscriber}
end

# A registry that also captures recorded fields, so an adopted span's
# enrichment is observable while the current span is tracked.
private class RecordingRegistry < Tracing::Registry
  getter records = [] of Tuple(UInt64, String, String)

  def record(id : Tracing::Core::Span::Id, values : Tracing::Core::Span::Record) : Nil
    visitor = SpanCaptureVisitor.new
    values.values.visit(visitor)
    visitor.pairs.each { |(field, value)| @records << {id.id, field, value} }
  end
end

# Metadata for a span declaring `fields` plus the completion-parent marker.
private def completion_parent_metadata(fields : Array(String)) : Tracing::Metadata
  names = [Crig::Telemetry::COMPLETION_PARENT_MARKER_FIELD] + fields
  field_set = Tracing::Field::FieldSet.new(
    names.map { |name| Tracing::Field::Field.new(name) }
  )
  Tracing::Metadata.new("parent", "application", Tracing::Level::INFO, fields: field_set)
end

describe Crig::Telemetry::SpanBuilder do
  it "opens a modality span with its canonical name, target and fields" do
    _, attributes, subscriber = build_captured_span("openai", "text-embedding-3-small", GenAiOperation::Embeddings)

    attributes.metadata.name.should eq("embeddings")
    attributes.metadata.target.should eq("crig::modalities")

    declared = attributes.metadata.fields.fields.map(&.name)
    [
      "gen_ai.operation.name",
      "gen_ai.provider.name",
      "gen_ai.request.model",
      "gen_ai.response.id",
      "gen_ai.response.model",
      "rig.provider_request_id",
      "gen_ai.usage.input_tokens",
      "gen_ai.usage.output_tokens",
      "gen_ai.usage.cache_read.input_tokens",
      "gen_ai.usage.cache_creation.input_tokens",
      "gen_ai.usage.tool_use_prompt_tokens",
      "gen_ai.usage.reasoning_tokens",
    ].each { |name| declared.should contain(name) }

    initial = SpanCaptureSubscriber.initial_values(attributes)
    initial["gen_ai.operation.name"].should eq("embeddings")
    initial["gen_ai.provider.name"].should eq("openai")
    initial["gen_ai.request.model"].should eq("text-embedding-3-small")
    # A field the response has not filled yet is declared, not recorded.
    initial.has_key?("gen_ai.response.id").should be_false
    subscriber.spans.size.should eq(1)
  end

  it "opens a completion span with the content fields its reply may fill" do
    _, attributes, _ = build_captured_span("anthropic", "claude-sonnet-5-5", GenAiOperation::Chat)

    attributes.metadata.name.should eq("chat")
    attributes.metadata.target.should eq("crig::completions")

    declared = attributes.metadata.fields.fields.map(&.name)
    [
      "gen_ai.system_instructions",
      "gen_ai.request.stream",
      "gen_ai.input.messages",
      "gen_ai.output.messages",
      "gen_ai.usage.input_tokens",
    ].each { |name| declared.should contain(name) }
  end

  it "names the span by the endpoint's own operation" do
    _, attributes, _ = build_captured_span("gemini", "gemini-3", GenAiOperation::GenerateContent)

    attributes.metadata.name.should eq("generate_content")
    attributes.metadata.target.should eq("crig::completions")
  end

  it "adopts a conforming completion-parent span and enriches it" do
    registry = RecordingRegistry.new

    adopted = nil
    marker_id = nil
    Tracing::Subscriber.with_default(registry) do
      marker = Tracing::Span.new(
        completion_parent_metadata(Crig::Telemetry::COMPLETION_PARENT_REQUIRED_FIELDS)
      )
      marker_id = marker.id
      marker.in_scope do
        adopted = SpanBuilder.new("openai", "gpt-5", GenAiOperation::Chat).build
      end
    end

    adopted.not_nil!.id.should eq(marker_id)
    recorded = registry.records.map { |(_id, field, value)| {field, value} }
    recorded.should contain({"gen_ai.operation.name", "chat"})
    recorded.should contain({"gen_ai.provider.name", "openai"})
    recorded.should contain({"gen_ai.request.model", "gpt-5"})
  end

  # The request's opted-in system instructions reach an adopted parent too: the
  # field is one a completion parent must declare, so a runtime that enabled
  # content telemetry sees them on its own span (upstream
  # `adopt_completion_parent`).
  it "records opted-in system instructions on an adopted parent" do
    registry = RecordingRegistry.new

    Tracing::Subscriber.with_default(registry) do
      parent = Tracing::Span.new(
        completion_parent_metadata(Crig::Telemetry::COMPLETION_PARENT_REQUIRED_FIELDS)
      )
      parent.in_scope do
        SpanBuilder.new("openai", "gpt-5", GenAiOperation::Chat)
          .system_instructions("follow policy", true)
          .build
      end
    end

    recorded = registry.records.map { |(_id, field, value)| {field, value} }
    recorded.should contain({"gen_ai.system_instructions", %([{"type":"text","content":"follow policy"}])})
  end

  it "does not adopt a marker span missing a required field" do
    registry = Tracing::Registry.new

    fresh_id = nil
    marker_id = nil
    Tracing::Subscriber.with_default(registry) do
      marker = Tracing::Span.new(
        completion_parent_metadata(["gen_ai.operation.name", "gen_ai.provider.name"])
      )
      marker_id = marker.id
      marker.in_scope do
        fresh_id = SpanBuilder.new("openai", "gpt-5", GenAiOperation::Chat).build.id
      end
    end

    fresh_id.should_not eq(marker_id)
    fresh_id.should_not be_nil
  end

  it "does not adopt an unrelated ambient span" do
    registry = Tracing::Registry.new

    fresh_id = nil
    ambient_id = nil
    Tracing::Subscriber.with_default(registry) do
      ambient = Tracing::Span.new(
        Tracing::Metadata.new("ambient", "application", Tracing::Level::INFO)
      )
      ambient_id = ambient.id
      ambient.in_scope do
        fresh_id = SpanBuilder.new("openai", "gpt-5", GenAiOperation::Chat).build.id
      end
    end

    fresh_id.should_not eq(ambient_id)
    fresh_id.should_not be_nil
  end

  # upstream `content_attributes_follow_gen_ai_semantic_convention_json_shapes`
  it "serializes system instructions only when content telemetry is enabled" do
    Crig::Telemetry.system_instructions_json("follow policy", true).should eq(
      %([{"type":"text","content":"follow policy"}])
    )
    Crig::Telemetry.system_instructions_json("secret", false).should be_nil
    Crig::Telemetry.system_instructions_json(nil, true).should be_nil
  end

  # upstream `completion_span_uses_canonical_names_fields_and_initial_attributes`
  it "records opted-in system instructions as an initial field" do
    span = nil
    subscriber = with_span_capture do |_capture|
      span = SpanBuilder.new("openai", "gpt-5", GenAiOperation::Chat)
        .system_instructions("system prompt", true)
        .build
    end

    attributes = subscriber.spans.first[0]
    initial = SpanCaptureSubscriber.initial_values(attributes)
    initial["gen_ai.system_instructions"].should eq(
      %([{"type":"text","content":"system prompt"}])
    )
    span.not_nil!.disabled?.should be_false
  end

  # upstream `telemetry/equivalence_tests.rs::modality_spans_ignore_system_instructions`:
  # system instructions are a completion fact, so a modality span is identical
  # whether or not a caller offers them.
  it "ignores system instructions on a modality span" do
    plain = nil
    plain_subscriber = with_span_capture do |_capture|
      plain = SpanBuilder.new("prov", "model", Crig::Telemetry::GenAiOperation::Rerank).build
    end
    with_instructions_subscriber = with_span_capture do |_capture|
      SpanBuilder.new("prov", "model", Crig::Telemetry::GenAiOperation::Rerank)
        .system_instructions("sys", true)
        .build
    end

    plain.should_not be_nil
    with_instructions = SpanCaptureSubscriber.initial_values(with_instructions_subscriber.spans.first[0])
    plain_initial = SpanCaptureSubscriber.initial_values(plain_subscriber.spans.first[0])
    with_instructions.should eq(plain_initial)
    with_instructions.has_key?("gen_ai.system_instructions").should be_false
  end

  it "leaves system instructions unrecorded unless they are opted in" do
    {nil => true, "system prompt" => false}.each do |instructions, enabled|
      subscriber = with_span_capture do |_capture|
        SpanBuilder.new("openai", "gpt-5", GenAiOperation::Chat)
          .system_instructions(instructions, enabled)
          .build
      end

      initial = SpanCaptureSubscriber.initial_values(subscriber.spans.first[0])
      initial.has_key?("gen_ai.system_instructions").should be_false
    end
  end
end
