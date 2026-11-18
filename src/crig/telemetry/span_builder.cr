require "tracing"
require "../telemetry"

module Crig
  module Telemetry
    # Builds an operation's canonical GenAI span (upstream `SpanBuilder`,
    # #2390). A completion adopts the current span when it is a conforming
    # completion parent; every operation otherwise opens a fresh span whose
    # declared fields its response fills.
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

      # The content fields only a completion span declares (upstream's
      # sensitive-input/output slots).
      COMPLETION_FIELDS = [
        GEN_AI_SYSTEM_INSTRUCTIONS,
        GEN_AI_INPUT_MESSAGES,
        GEN_AI_OUTPUT_MESSAGES,
      ]

      def initialize(
        @provider : String,
        @request_model : String,
        @operation : GenAiOperation,
      )
        @system_instructions = nil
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
        names << GEN_AI_SYSTEM_INSTRUCTIONS if @operation.completion?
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
        Tracing::Span.new(metadata, values)
      end

      private def target : String
        @operation.completion? ? "crig::completions" : "crig::modalities"
      end

      private def record(values : Tracing::Field::ValueSet, name : String, value : String) : Nil
        values.record(Tracing::Field::Field.new(name), value)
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
        current
      end
    end
  end
end
