require "json"
require "../../../wire"
require "../../internal/wire"
require "./interaction_sse_event"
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

          # A frame as the wire decoded it: one SSE event or the whole resource.
          def self.classify(data : String) : Crig::Wire::WireEvent(InteractionsEvent)
            Crig::Providers::Internal::Wire.classify_or_untagged(
              data,
              "event_type",
              ->(frame : String) { classify_tagged(frame) },
              ->(frame : String) { classify_whole(frame) },
            )
          end

          # A `event_type`-tagged frame: a known tag must decode fully, an
          # unlisted one is unmodeled.
          private def self.classify_tagged(data : String) : Crig::Wire::WireEvent(InteractionsEvent)
            Crig::Providers::Internal::Wire.classify_tagged_frame(
              data,
              "event_type",
              ->(event_type : String) { KNOWN_EVENT_TYPES.includes?(event_type) },
            ) do |json|
              InteractionsEvent.sse(InteractionSseEvent.from_json(json))
            end
          end

          # The unary reply, a whole interaction resource.
          private def self.classify_whole(data : String) : Crig::Wire::WireEvent(InteractionsEvent)
            Crig::Providers::Internal::Wire.classify_marker_keyed_frame(
              data,
              INTERACTION_MARKER_KEYS,
            ) do |json|
              InteractionsEvent.whole(Interaction.from_json(json))
            end
          end
        end
      end
    end
  end
end
