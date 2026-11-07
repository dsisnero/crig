require "json"
require "./observation_sink"

module Crig
  module Observe
    # A provider error envelope as a payload spells it (upstream
    # `observe::adapter::ObservedError`, #2502), including one carried under
    # HTTP 200. Every field is optional and every forwarded string is scrubbed.
    struct ObservedError
      # The envelope's code: a string, a number, or an unmodeled value.
      getter code : JSON::Any?
      # The envelope's `type` (or `status`) kind.
      getter kind : String?
      # The envelope's message.
      getter message : String?

      def initialize(
        @code : JSON::Any? = nil,
        @kind : String? = nil,
        @message : String? = nil,
      )
      end

      # Read an envelope from a payload's `error` object, or nil when the value
      # is not an object.
      def self.from_json_value(value : JSON::Any) : self?
        object = value.as_h?
        return unless object

        new(
          code: object["code"]?,
          kind: object["type"]?.try(&.as_s?) || object["status"]?.try(&.as_s?),
          message: object["message"]?.try(&.as_s?),
        )
      end

      # Emit this envelope as the attempt's error-envelope fact, scrubbed.
      # A string code is scrubbed, a number keeps its digits, and anything
      # else is `"[invalid]"`.
      def emit(sink : ObservationSink) : Nil
        sink.emit(
          AdapterEvent.error_envelope(
            code: scrubbed_code(sink),
            status: @kind.try { |kind| sink.scrub(kind) },
            message: @message.try { |message| sink.scrub(message) },
          )
        )
      end

      private def scrubbed_code(sink : ObservationSink) : String?
        value = @code
        return unless value

        case raw = value.raw
        when String  then sink.scrub(raw)
        when Int64   then raw.to_s
        when Float64 then raw.to_s
        else              "[invalid]"
        end
      end
    end
  end
end
