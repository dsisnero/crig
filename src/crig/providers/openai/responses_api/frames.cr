require "json"

module Crig
  module Providers
    module OpenAI
      # The frame vocabulary of the Responses wire (upstream
      # `responses_api/streaming.rs`): which event types rig decodes, how one
      # frame decodes into its legacy typed chunk, and how a replayed frame is
      # repaired. The wire shares the vocabulary and classifies raw JSON;
      # typed chunk/repair consumers retire with the public WebSocket API in P8.
      module ResponsesFrames
        # The frame types rig decodes: the reply's lifecycle events and the
        # item events the decoder assembles the turn from. An invented type is
        # skipped for forward compatibility (upstream
        # `is_known_responses_event_type`).
        KNOWN_TYPES = Set{
          "response.created",
          "response.queued",
          "response.in_progress",
          "response.completed",
          "response.failed",
          "response.incomplete",
          "response.output_item.added",
          "response.output_item.done",
          "response.content_part.added",
          "response.content_part.done",
          "response.output_text.delta",
          "response.output_text.done",
          "response.refusal.delta",
          "response.refusal.done",
          "response.function_call_arguments.delta",
          "response.function_call_arguments.done",
          "response.custom_tool_call_input.delta",
          "response.custom_tool_call_input.done",
          "response.reasoning_summary_part.added",
          "response.reasoning_summary_part.done",
          "response.reasoning_summary_text.delta",
          "response.reasoning_summary_text.done",
          "response.reasoning_text.delta",
          "response.reasoning_text.done",
        }

        # The envelope fields a codex replay frame may omit (upstream
        # `repair_envelope_less_frame`).
        ENVELOPE_FIELDS = ["sequence_number", "output_index", "content_index", "summary_index"]

        # The response lifecycle events, each of which carries the response
        # object under `response` (upstream `is_lifecycle_event`). A reply's
        # document is rebuilt from them.
        LIFECYCLE_TYPES = Set{
          "response.created",
          "response.queued",
          "response.in_progress",
          "response.completed",
          "response.failed",
          "response.incomplete",
        }

        # Whether `kind` is a response lifecycle event, which states the response
        # object under `response`.
        def self.lifecycle_event?(kind : String) : Bool
          LIFECYCLE_TYPES.includes?(kind)
        end

        # Decode one known frame into its typed chunk. Any shape this client
        # cannot decode is a corrupt frame, never an unmodeled one: the
        # classifier only calls this for a type rig claims to model.
        def self.parse_chunk(data : String) : StreamingCompletionChunk
          value = JSON.parse(data)
          if value["response"]?
            StreamingResponseChunk.new(ResponseChunk.from_json(data))
          else
            StreamingDeltaChunk.new(ItemChunk.from_json_value(value))
          end
        rescue error : JSON::ParseException
          raise error
        rescue error
          # A missing envelope field or an unmodeled payload surfaces as a
          # corrupt frame too (upstream's serde errors are all `Corrupt`).
          raise JSON::ParseException.new(error.message || "undecodable Responses frame", 0, 0)
        end

        # Fill the envelope fields a frame may omit with the only value that
        # states nothing: zero (upstream `repair_envelope_less_frame`).
        # `nil` when the frame is not an object or is not valid JSON.
        def self.repair_envelope(data : String) : String?
          value = JSON.parse(data)
          object = value.as_h? || return
          ENVELOPE_FIELDS.each do |field|
            object[field] = JSON::Any.new(0_i64) unless object.has_key?(field)
          end
          object.to_json
        rescue JSON::ParseException
          nil
        end

        # The repaired frame, or the frame itself when it cannot be repaired:
        # a codex replay is salvaged where possible and left for the decoder to
        # report where not.
        def self.repaired_envelope(data : String) : String
          repair_envelope(data) || data
        end

        # Whether a frame states the provider's failure rather than more of the
        # turn: a bare `error` event, or a `response.failed` chunk carrying the
        # provider's own reason.
        def self.failure_frame?(data : String) : Bool
          case type_of(data)
          when "error", "response.failed" then true
          else                                 false
          end
        end

        # Whether a frame is the bare `error` event, which carries no envelope
        # and is the wire's own terminal failure (upstream `is_error_event`).
        def self.error_event?(data : String) : Bool
          type_of(data) == "error"
        end

        # The frame's `type`, or `nil` when it states none.
        def self.type_of(data : String) : String?
          JSON.parse(data)["type"]?.try(&.as_s?)
        rescue JSON::ParseException
          nil
        end
      end
    end
  end
end
