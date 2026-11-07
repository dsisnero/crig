require "json"
require "../../../observe/adapter_event"
require "../../../observe/adapter_usage"
require "../../../observe/adapter_verdict"
require "../../../observe/observation_sink"
require "../../../observe/observed_error"

module Crig
  module Providers
    module OpenAI
      # Reads a Responses payload's observation facts before normalization
      # discards them (upstream `responses_api::wire::project_payload`, #2502):
      # the verdict, the model, the response id, the usage and any error
      # envelope.
      #
      # The unary reply is the response object itself; a stream event wraps
      # that object under `response` (`response.created`, `.completed`,
      # `.failed`, `.incomplete`) or, for `error`, carries the envelope's fields
      # itself.
      module ResponsesProjection
        # The projector `Encoded#with_projection` carries.
        PROJECT = ->(payload : Bytes, sink : Crig::Observe::ObservationSink) do
          project(payload, sink)
        end

        def self.project(payload : Bytes, sink : Crig::Observe::ObservationSink) : Nil
          object = begin
            JSON.parse(String.new(payload)).as_h?
          rescue JSON::ParseException
            nil
          end
          return unless object

          if object["type"]?.try(&.as_s?) == "error"
            emit_error_event(object, sink)
            return
          end

          body = object["response"]?.try(&.as_h?) || object
          if usage = body["usage"]?.try(&.as_h?)
            sink.emit(Crig::Observe::AdapterEvent.usage(usage_snapshot(usage)))
          end

          # `status` is the provider's verdict; `in_progress` on a stream's
          # opening event is not one yet, so it is left out of the projection.
          status = body["status"]?.try(&.as_s?)
          finish = status unless status.nil? || status == "in_progress" || status == "queued"
          verdict = Crig::Observe::AdapterVerdict.new(
            finish_reason: finish.try { |value| sink.scrub(value) },
            detail: incomplete_reason(body).try { |value| sink.scrub(value) },
            model: body["model"]?.try(&.as_s?).try { |value| sink.scrub(value) },
          )
          response_id = body["id"]?.try(&.as_s?).try { |value| sink.scrub(value) }
          sink.provider(verdict, response_id)

          if error = body["error"]?
            Crig::Observe::ObservedError.from_json_value(error).try(&.emit(sink))
          end
        end

        # The stream `error` event carries its envelope either nested under
        # `error` or as its own top-level fields; the nested form names the
        # error type.
        private def self.emit_error_event(
          object : Hash(String, JSON::Any),
          sink : Crig::Observe::ObservationSink,
        ) : Nil
          nested = object["error"]?.try(&.as_h?)
          error =
            if nested
              Crig::Observe::ObservedError.from_json_value(JSON::Any.new(nested))
            else
              Crig::Observe::ObservedError.new(
                code: object["code"]?,
                message: object["message"]?.try(&.as_s?),
              )
            end
          error.try(&.emit(sink))
        end

        private def self.usage_snapshot(usage : Hash(String, JSON::Any)) : Crig::Observe::AdapterUsage
          Crig::Observe::AdapterUsage.new(
            input_tokens: Crig::Observe.lenient_count(usage["input_tokens"]?),
            output_tokens: Crig::Observe.lenient_count(usage["output_tokens"]?),
            total_tokens: Crig::Observe.lenient_count(usage["total_tokens"]?),
            cached_input_tokens: Crig::Observe.lenient_count(
              usage["input_tokens_details"]?.try(&.as_h?).try(&.["cached_tokens"]?)
            ),
            reasoning_tokens: Crig::Observe.lenient_count(
              usage["output_tokens_details"]?.try(&.as_h?).try(&.["reasoning_tokens"]?)
            ),
          )
        end

        private def self.incomplete_reason(body : Hash(String, JSON::Any)) : String?
          body["incomplete_details"]?.try(&.as_h?).try(&.["reason"]?).try(&.as_s?)
        end
      end
    end
  end
end
