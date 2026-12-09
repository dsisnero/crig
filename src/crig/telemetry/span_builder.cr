require "tracing"
require "../telemetry"

module Crig
  module Telemetry
    # Builds an operation's canonical GenAI span (upstream `SpanBuilder`,
    # #2390, #2724). A completion adopts the current span when it is a
    # conforming completion parent; every operation otherwise opens a fresh
    # span whose declared fields its response fills. Streaming is a delivery
    # mode recorded as `gen_ai.request.stream`, never an operation.
    #
    # The port's target names are `crig::completions` and `crig::modalities`
    # where upstream writes `rig::…` (the crate is `crig`).
    class SpanBuilder
      # The fields every canonical span declares and its response may fill. A
      # field the provider did not report stays unset.
      DECLARED_FIELDS = [
        GEN_AI_RESPONSE_ID,
        GEN_AI_RESPONSE_MODEL,
        PROVIDER_REQUEST_ID_FIELD,
        GEN_AI_USAGE_INPUT_TOKENS,
        GEN_AI_USAGE_OUTPUT_TOKENS,
        GEN_AI_USAGE_CACHED_INPUT,
        GEN_AI_USAGE_CACHE_CREATION,
        GEN_AI_USAGE_TOOL_USE_PROMPT,
        GEN_AI_USAGE_REASONING,
      ]

      # The header fields only a completion span declares: the instructions it
      # was sent with (upstream's sensitive-input slot) and its delivery mode.
      COMPLETION_HEADER_FIELDS = [
        GEN_AI_SYSTEM_INSTRUCTIONS,
        GEN_AI_REQUEST_STREAM,
      ]

      # The content fields only a completion span declares (upstream's
      # sensitive-output slot).
      COMPLETION_FIELDS = [
        GEN_AI_INPUT_MESSAGES,
        GEN_AI_OUTPUT_MESSAGES,
      ]

      def initialize(
        @provider : String,
        @request_model : String,
        @operation : GenAiOperation,
      )
        @system_instructions = nil
        # A deprecated streaming variant implies the mode the caller meant;
        # `streaming` states it explicitly.
        @streaming = @operation.implied_streaming
      end

      # Record whether the request streams its response, as
      # `gen_ai.request.stream` (upstream `SpanBuilder::streaming`). Only a
      # completion span records it.
      def streaming(streaming : Bool) : self
        @streaming = streaming
        self
      end

      # Record the request's system instructions as an initial field when
      # content telemetry is enabled (upstream `SpanBuilder::system_instructions`).
      # Only a completion span carries them.
      def system_instructions(instructions : String?, record_content : Bool) : self
        @system_instructions = Crig::Telemetry.system_instructions_json(instructions, record_content)
        self
      end

      # The span the call runs under.
      def build : Tracing::Span
        if @operation.completion? && (parent = adopt_completion_parent)
          return parent
        end

        names = [GEN_AI_OPERATION_NAME, GEN_AI_PROVIDER_NAME, GEN_AI_REQUEST_MODEL]
        names.concat(COMPLETION_HEADER_FIELDS) if @operation.completion?
        names.concat(DECLARED_FIELDS)
        names.concat(COMPLETION_FIELDS) if @operation.completion?
        fields = Tracing::Field::FieldSet.new(
          names.map { |name| Tracing::Field::Field.new(name) }
        )
        metadata = Tracing::Core::Metadata.new(
          @operation.as_str,
          target,
          Tracing::Level::INFO,
          fields: fields,
        )
        values = Tracing::Field::ValueSet.new(fields)
        record(values, GEN_AI_OPERATION_NAME, @operation.as_str)
        record(values, GEN_AI_PROVIDER_NAME, @provider)
        record(values, GEN_AI_REQUEST_MODEL, @request_model)
        # System instructions are a completion fact: a modality span neither
        # declares the field nor carries it (upstream
        # `modality_spans_ignore_system_instructions`), so a caller passing them
        # to a modality builder changes nothing.
        if @operation.completion? && (instructions = @system_instructions)
          record(values, GEN_AI_SYSTEM_INSTRUCTIONS, instructions)
        end
        span = Tracing::Span.new(metadata, values)
        record_streaming(span) if @operation.completion?
        span
      end

      private def target : String
        @operation.completion? ? "crig::completions" : "crig::modalities"
      end

      private def record(values : Tracing::Field::ValueSet, name : String, value : String) : Nil
        values.record(Tracing::Field::Field.new(name), value)
      end

      # Record the delivery mode the caller stated. A completion that states
      # none records nothing, so a unary request that never says "unary" is
      # not reported as streaming or as not streaming.
      private def record_streaming(span : Tracing::Span) : Nil
        streaming = @streaming
        return if streaming.nil?

        span.record_field(GEN_AI_REQUEST_STREAM, streaming)
      end

      # The current span, enriched with this request, when a completion-parent
      # span declares the marker and every required field. An incomplete
      # marker span is not adopted; its warning is a later item.
      private def adopt_completion_parent : Tracing::Span?
        current = Tracing::Span.current
        return if current.disabled?

        metadata = current.metadata
        return unless metadata

        case Crig::Telemetry.classify_completion_parent(metadata)
        in .adopt?
          # The conforming parent takes this request's facts.
        in .reject_missing_fields?
          Crig::Telemetry.warn_incomplete_completion_parent(metadata)
          return
        in .not_a_parent?
          return
        end

        current.record_field(GEN_AI_OPERATION_NAME, @operation.as_str)
        current.record_field(GEN_AI_PROVIDER_NAME, @provider)
        current.record_field(GEN_AI_REQUEST_MODEL, @request_model)
        # The delivery mode is not one of the required fields, so a parent
        # written against the old contract may not declare it — and upstream's
        # `Span::record` ignores a field its span never declared.
        if Crig::Telemetry.declares_field?(metadata, GEN_AI_REQUEST_STREAM)
          record_streaming(current)
        end
        # The request's opted-in system instructions reach the parent too (the
        # field is one an adopted parent must declare).
        if instructions = @system_instructions
          current.record_field(GEN_AI_SYSTEM_INSTRUCTIONS, instructions)
        end
        current
      end
    end
  end
end
