require "json"
require "./messages_counts"
require "../../../observe/adapter_event"
require "../../../observe/adapter_usage"
require "../../../observe/adapter_verdict"
require "../../../observe/observation_sink"
require "../../../observe/observed_error"

module Crig
  module Providers
    module Anthropic
      module Wire
        # Reads a Messages payload's observation facts before normalization
        # discards them (upstream `MessagesDecoder::project`, #2502): the stop
        # reason, model, message id, usage and any error envelope, on the unary
        # reply and on the stream's `message_start`, `message_delta` and `error`
        # events.
        #
        # Every field is optional: `message_start` nests the message, and
        # `message_delta` carries the stop reason in `delta` with a usage
        # snapshot of its own.
        module MessagesProjection
          # The projector `Encoded#with_projection` carries.
          PROJECT = ->(payload : Bytes, sink : Crig::Observe::ObservationSink) do
            project(payload, sink)
          end

          def self.project(payload : Bytes, sink : Crig::Observe::ObservationSink) : Nil
            object = begin
              Crig::JSONUtils.parse_full_width(String.new(payload)).as_h?
            rescue JSON::ParseException
              nil
            end
            return unless object

            message = object["message"]?.try(&.as_h?)
            # Anthropic reports the prompt on `message_start` and the answer's
            # running total on each `message_delta`: each is a snapshot of what
            # it knows, never a sum.
            usage = object["usage"]?.try(&.as_h?) ||
                    message.try(&.["usage"]?).try(&.as_h?)
            if usage
              sink.emit(Crig::Observe::AdapterEvent.usage(usage_snapshot(usage)))
            end

            stop_reason = nested(message, object, "stop_reason")
            stop_reason ||= object["delta"]?.try(&.["stop_reason"]?).try(&.as_s?)
            verdict = Crig::Observe::AdapterVerdict.new(
              finish_reason: stop_reason.try { |value| sink.scrub(value) },
              model: nested(message, object, "model").try { |value| sink.scrub(value) },
            )
            response_id = nested(message, object, "id").try { |value| sink.scrub(value) }
            sink.provider(verdict, response_id)

            if error = object["error"]?
              Crig::Observe::ObservedError.from_json_value(error).try(&.emit(sink))
            end
          end

          # A field from the nested `message` when it names one, else the
          # payload's own.
          private def self.nested(
            message : Hash(String, JSON::Any)?,
            object : Hash(String, JSON::Any),
            key : String,
          ) : String?
            (message.try(&.[key]?) || object[key]?).try(&.as_s?)
          end

          private def self.usage_snapshot(usage : Hash(String, JSON::Any)) : Crig::Observe::AdapterUsage
            counts = MessagesCounts.new(JSON::Any.new(usage))
            Crig::Observe::AdapterUsage.new(
              input_tokens: counts.input,
              output_tokens: counts.output,
              cached_input_tokens: counts.cache_read,
              reasoning_tokens: counts.thinking,
            )
          end
        end
      end
    end
  end
end
