require "json"
require "./event"
require "./frames"
require "../../internal/wire"
require "../../../wire"

module Crig
  module Providers
    module OpenAI
      # What one Responses payload is (upstream `classify_responses_payload`,
      # v0.44 #2258): the wire's decoder and its reply's reassembler route by
      # this one classification, so a frame cannot be decoded as one shape and
      # folded as another.
      #
      # Two doors answer it from the same vocabulary: `route` states a payload's
      # shape alone (upstream's shape-only `ResponsesEvent`), which is what a
      # reply's document needs — a frame whose envelope the decoder must repair
      # before it decodes is still part of the document — and `classify`
      # additionally decodes each frame into the chunk the decoder folds.
      module ResponsesClassifier
        # The shape of one payload, decided without decoding it (upstream's
        # `ResponsesEvent`).
        enum Shape
          # A stream event of a `type` rig models.
          Frame
          # The unary reply body.
          Whole
          # The provider's error: the stream's `error` event, or a success body
          # holding an error envelope instead of a response.
          Failure
          # The `[DONE]` sentinel. The provider's end is its terminal event.
          Sentinel
          # Valid JSON of no shape this client knows.
          Unrecognized
        end

        # One routed payload: its shape, the event's `type` when it is a frame,
        # and the payload as stated when it is a frame or a whole body.
        struct Routed
          getter shape : Shape
          getter event_type : String?
          getter value : JSON::Any?

          def initialize(@shape : Shape, @event_type : String? = nil, @value : JSON::Any? = nil)
          end
        end

        # The keys a response object — or the error envelope a success body can
        # hold instead — always has one of.
        WHOLE_BODY_MARKERS = ["object", "output", "status", "id", "error"]

        # What `data` is, by shape alone. A payload naming a `type` rig models
        # is that frame; one naming any other type is unmodeled; one naming none
        # is the unary reply body (or the error envelope a success body holds
        # instead).
        def self.route(data : String) : Routed
          return Routed.new(Shape::Sentinel) if data.strip == "[DONE]"

          value =
            begin
              JSON.parse(data)
            rescue JSON::ParseException
              return Routed.new(Shape::Unrecognized)
            end
          fields = value.as_h? || return Routed.new(Shape::Unrecognized)

          if event_type = fields["type"]?.try(&.as_s?)
            return Routed.new(Shape::Failure) if event_type == "error"
            return Routed.new(Shape::Frame, event_type, value) if ResponsesFrames::KNOWN_TYPES.includes?(event_type)

            return Routed.new(Shape::Unrecognized)
          end

          return Routed.new(Shape::Unrecognized) unless fields.keys.any? { |key| WHOLE_BODY_MARKERS.includes?(key) }

          # An envelope whose `error` is the body's only state is the provider's
          # error, not a response.
          error = fields["error"]?
          if error && !error.raw.nil? && !fields.has_key?("output") && !fields.has_key?("status")
            Routed.new(Shape::Failure)
          else
            Routed.new(Shape::Whole, value: value)
          end
        end

        # Recognize the sentinel and the bare error event, then try the frame,
        # whole-body and error-envelope classifiers in order, decoding each into
        # the event the decoder folds. A frame whose type rig does not model is
        # unmodeled, not corrupt.
        def self.classify(data : String) : Crig::Wire::WireEvent(ResponsesEvent)
          return Crig::Wire::WireEvent(ResponsesEvent).known(ResponsesEvent.sentinel) if data.strip == "[DONE]"
          # A bare `error` event carries no envelope and is this wire's own
          # terminal failure.
          if ResponsesFrames.error_event?(data)
            return Crig::Wire::WireEvent(ResponsesEvent).known(ResponsesEvent.failure(data))
          end

          Crig::Providers::Internal::Wire.classify_or(
            data,
            ->(payload : String) { classify_frame(payload) },
            ->(payload : String) {
              Crig::Providers::Internal::Wire.classify_or(
                payload,
                ->(body : String) { classify_whole_body(body) },
                ->(body : String) { classify_error_envelope(body) },
              )
            },
          )
        end

        # A frame rig models by its `type` tag.
        private def self.classify_frame(data : String) : Crig::Wire::WireEvent(ResponsesEvent)
          Crig::Providers::Internal::Wire.classify_tagged_frame(
            data,
            "type",
            ->(kind : String) { ResponsesFrames::KNOWN_TYPES.includes?(kind) },
          ) do |payload|
            ResponsesEvent.frame(payload, ResponsesFrames.parse_chunk(payload))
          end
        end

        # The unary reply: the response object itself, which carries no `type`
        # discriminator because it is not an event.
        private def self.classify_whole_body(data : String) : Crig::Wire::WireEvent(ResponsesEvent)
          Crig::Providers::Internal::Wire.classify_marker_keyed_frame(
            data,
            WHOLE_BODY_MARKERS,
          ) do |payload|
            ResponsesEvent.whole(CompletionResponsePayload.from_json(payload))
          end
        end

        # A success whose body is the provider's error envelope instead of a
        # response. The envelope's own `error` field is the proof of its shape;
        # the error itself is built from the raw body the provider stated.
        private def self.classify_error_envelope(data : String) : Crig::Wire::WireEvent(ResponsesEvent)
          Crig::Providers::Internal::Wire.classify_marker_keyed_frame(
            data,
            ["error"],
          ) do |payload|
            ResponsesEvent.failure(payload)
          end
        end
      end
    end
  end
end
