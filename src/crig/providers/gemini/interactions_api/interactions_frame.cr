require "json"
require "../../../wire"
require "../../internal/wire"
require "./interactions_event"
require "../interactions_api"

module Crig
  module Providers
    module Gemini
      module Interactions
        # How an Interactions reply is told apart frame by frame (upstream
        # `interactions_api/streaming.rs`, #2538): a tagged SSE event, or the
        # whole interaction resource a unary reply delivers.
        #
        # Only an *untagged* frame falls back to the whole-resource shape. A
        # frame carrying `event_type` that fails its typed decode stays corrupt,
        # rather than passing for a whole interaction and ending the reply as if
        # it had completed.
        module InteractionsFrame
          # Recognized Interactions SSE tags. A listed event must decode fully;
          # an unlisted tag is unknown.
          KNOWN_EVENT_TYPES = %w[
            interaction.created
            interaction.completed
            interaction.status_update
            step.start
            step.delta
            step.stop
            error
          ]

          # Whole-resource markers: a frame carrying any of them is the
          # interaction itself, not a malformed event.
          INTERACTION_MARKER_KEYS = %w[steps status usage object id]

          # The shape of one frame, decided without decoding it (upstream's
          # `InteractionsEvent`, which keeps an event's fields verbatim and a
          # whole resource as the map it states).
          enum Shape
            # A tagged event whose tag this wire models.
            Event
            # The whole interaction resource.
            Whole
            # No shape this client knows: an unlisted tag, the sentinel, or JSON
            # that is no object.
            Unrecognized
          end

          # One routed frame: its shape, the event's `event_type` when it is an
          # event, and the frame as the provider stated it.
          struct Routed
            getter shape : Shape
            getter event_type : String?
            getter value : JSON::Any?

            def initialize(@shape : Shape, @event_type : String? = nil, @value : JSON::Any? = nil)
            end
          end

          # A frame as the wire decoded it: one SSE event or the whole resource.
          def self.classify(data : String) : Crig::Wire::WireEvent(InteractionsEvent)
            Crig::Providers::Internal::Wire.classify_or_untagged(
              data,
              "event_type",
              ->(frame : String) { classify_tagged(frame) },
              ->(frame : String) { classify_whole(frame) },
            )
          end

          # What `data` is, by shape alone. The decoder additionally decodes an
          # event's payload into the chunk it folds; a reply's document needs
          # only the shape, because it rebuilds the resource from the fields the
          # provider stated — including a delta kind this wire's typed
          # vocabulary does not model yet.
          def self.route(data : String) : Routed
            value =
              begin
                Crig::JSONUtils.parse_full_width(data)
              rescue JSON::ParseException
                return Routed.new(Shape::Unrecognized)
              end
            fields = value.as_h? || return Routed.new(Shape::Unrecognized)
            if event_type = fields["event_type"]?.try(&.as_s?)
              return Routed.new(Shape::Unrecognized) unless KNOWN_EVENT_TYPES.includes?(event_type)

              return Routed.new(Shape::Event, event_type, value)
            end
            return Routed.new(Shape::Unrecognized) unless marker_key?(fields)

            Routed.new(Shape::Whole, value: value)
          end

          # A `event_type`-tagged frame: a known tag must decode fully, an
          # unlisted one is unmodeled.
          private def self.classify_tagged(data : String) : Crig::Wire::WireEvent(InteractionsEvent)
            Crig::Providers::Internal::Wire.classify_tagged_frame(
              data,
              "event_type",
              ->(event_type : String) { KNOWN_EVENT_TYPES.includes?(event_type) },
            ) do |json|
              value = Crig::JSONUtils.parse_full_width(json)
              raise JSON::ParseException.new("Interactions event requires event_type", 0, 0) unless value.as_h?.try(&.["event_type"]?).try(&.as_s?)
              InteractionsEvent.new(InteractionsEvent::Kind::Sse, value)
            end
          end

          # The unary reply, a whole interaction resource.
          private def self.classify_whole(data : String) : Crig::Wire::WireEvent(InteractionsEvent)
            Crig::Providers::Internal::Wire.classify_marker_keyed_frame(
              data,
              INTERACTION_MARKER_KEYS,
            ) do |json|
              InteractionsEvent.new(InteractionsEvent::Kind::Whole, Crig::JSONUtils.parse_full_width(json))
            end
          end

          private def self.marker_key?(fields : Hash(String, JSON::Any)) : Bool
            fields.keys.any? { |key| INTERACTION_MARKER_KEYS.includes?(key) }
          end
        end
      end
    end
  end
end
