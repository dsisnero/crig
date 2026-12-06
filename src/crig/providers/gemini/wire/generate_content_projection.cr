require "json"
require "./generate_content_fields"
require "../../../observe/adapter_event"
require "../../../observe/adapter_usage"
require "../../../observe/adapter_verdict"
require "../../../observe/observation_sink"
require "../../../observe/observed_error"

module Crig
  module Providers
    module Gemini
      module Wire
        # Reads a GenerateContent payload's observation facts before
        # normalization discards them (upstream
        # `GenerateContentDecoder::project`, #2502): the usage report, the
        # finish reason, the prompt's block reason, the reply's identity, and
        # any in-band error envelope.
        #
        # The usage report is read on its own first, so a malformed candidate
        # cannot erase an otherwise valid usage report from a rejected reply.
        module GenerateContentProjection
          # The projector `Encoded#with_projection` carries.
          PROJECT = ->(payload : Bytes, sink : Crig::Observe::ObservationSink) do
            project(payload, sink)
          end

          def self.project(payload : Bytes, sink : Crig::Observe::ObservationSink) : Nil
            body = String.new(payload)
            value = begin
              Crig::JSONUtils.parse_full_width(body).as_h?
            rescue JSON::ParseException
              nil
            end

            # The counters come from the body's own tokens, so a count past the
            # signed range keeps its exact value; the rest of the report is read
            # from the parsed reply.
            if usage = value.try(&.["usageMetadata"]?).try(&.as_h?)
              sink.emit(Crig::Observe::AdapterEvent.usage(usage_snapshot(usage)))
            end
            return unless value

            candidate = value["candidates"]?.try(&.as_a?).try(&.first?).try(&.as_h?)
            feedback = value["promptFeedback"]?.try(&.as_h?)
            scrub = ->(field : JSON::Any?) { field.try(&.as_s?).try { |forwarded| sink.scrub(forwarded) } }
            verdict = Crig::Observe::AdapterVerdict.new(
              finish_reason: scrub.call(candidate.try(&.["finishReason"]?)),
              block_reason: scrub.call(feedback.try(&.["blockReason"]?)),
              detail: scrub.call(candidate.try(&.["finishMessage"]?)),
              model: scrub.call(value["modelVersion"]?),
            )
            sink.provider(verdict, scrub.call(value["responseId"]?))

            if error = value["error"]?
              Crig::Observe::ObservedError.from_json_value(error).try(&.emit(sink))
            end
          end

          # Gemini's own counters, kept distinct: the total is the provider's,
          # never a sum the projection derives.
          private def self.usage_snapshot(usage : Hash(String, JSON::Any)) : Crig::Observe::AdapterUsage
            Crig::Observe::AdapterUsage.new(
              input_tokens: reported_count(usage, "promptTokenCount"),
              output_tokens: reported_count(usage, "candidatesTokenCount"),
              total_tokens: reported_count(usage, "totalTokenCount"),
              cached_input_tokens: reported_count(usage, "cachedContentTokenCount"),
              reasoning_tokens: reported_count(usage, "thoughtsTokenCount"),
              tool_input_tokens: reported_count(usage, "toolUsePromptTokenCount"),
            )
          end

          private def self.reported_count(usage : Hash(String, JSON::Any), key : String) : UInt64?
            Crig::JSONUtils::Lenient.u64(JSON::Any.new(usage), key)
          end
        end
      end
    end
  end
end
