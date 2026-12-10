require "json"
require "./effect_id"
require "./effect_kind"
require "./handler_key"
require "./outcome"
require "../error_report"
require "../completion/stored_object"
require "../streaming/event"
require "../tool/result_context"

module Crig
  module Effect
    # One recorded exchange: the effect, who served it, and the answer (upstream
    # `effect::EffectRecord`, #2538).
    #
    # The outcome is a union here where upstream returns `Result`: an answer, or
    # the report a failure crossed the bus as. A record states exactly one of
    # them, so `#outcome` reads as either.
    struct EffectRecord
      # Explicitly published tool-result metadata, including on errors. Never
      # inbound authentication values or runtime scopes: nil means the tool
      # published nothing before resolving. **The wire field is required** —
      # `null` explicitly records no publication, and an omitted key cannot
      # establish whether an older recorder lost output, so it is refused.
      getter tool_output : Crig::Tool::ToolResultContext?
      # The dispatch's id.
      getter id : EffectId
      # The handler the effect was routed to.
      getter key : HandlerKey
      # The effect.
      getter kind : EffectKind
      # The answer: an outcome, or the report of the failure.
      getter outcome : Outcome | Crig::ErrorReport
      # A streamed dispatch's items, verbatim, when the recorder kept them. A
      # replayer re-emits these, so a replayed consumer sees the original
      # fragment boundaries rather than the fold.
      getter events : Crig::Streaming::Transcript?
      # Who a streamed dispatch's reply was from, as its relay stated it before
      # the first item, when the items are kept. A replayer sends it first, so a
      # replayed stream cut short knows its origin.
      getter stream_origin : Crig::Completion::Origin?
      # The parent dispatch of a nested handler call, or nil for a root dispatch.
      getter parent : EffectId?
      # The dispatching program or run's stable label, never a runtime handle.
      getter scope : String?

      def initialize(
        @tool_output : Crig::Tool::ToolResultContext?,
        @id : EffectId,
        @key : HandlerKey,
        @kind : EffectKind,
        @outcome : Outcome | Crig::ErrorReport,
        @events : Crig::Streaming::Transcript? = nil,
        @stream_origin : Crig::Completion::Origin? = nil,
        @parent : EffectId? = nil,
        @scope : String? = nil,
      )
      end

      # The fields upstream writes: `tool_output` and the three required ones
      # always, the transcript, parent and scope only when they carry something.
      # The outcome is serde's externally tagged `Result`, `{"Ok": …}` or
      # `{"Err": …}`.
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "tool_output" do
            if output = @tool_output
              output.to_json(json)
            else
              json.null
            end
          end
          json.field "id", @id
          json.field "key", @key
          json.field "kind" { @kind.to_json(json) }
          json.field "outcome" do
            case answer = @outcome
            when Outcome
              json.object { json.field "Ok" { answer.to_json(json) } }
            when Crig::ErrorReport
              json.object { json.field "Err" { answer.to_json(json) } }
            end
          end
          if events = @events
            json.field "events" { events.to_json(json) }
          end
          if origin = @stream_origin
            json.field "stream_origin" { origin.to_json(json) }
          end
          if parent = @parent
            json.field "parent", parent
          end
          if scope = @scope
            json.field "scope", scope
          end
        end
      end

      # Every field is read from its own token (`StoredObject`), so the answer
      # inside keeps a nested history's exact offsets and an id past the signed
      # range reads back whole.
      def self.new(pull : JSON::PullParser) : self
        object = Crig::Completion::StoredObject.new(pull)

        # `tool_output` must be present, and only its own key may be read this
        # way: `null` says "nothing published", an absent key says nothing.
        unless object.has_key?("tool_output")
          raise Crig::ProviderError.response("An effect record requires its tool_output field")
        end

        new(
          tool_output: object.optional("tool_output", Crig::Tool::ToolResultContext),
          id: EffectId.from_raw(unsigned(object, "id")),
          key: HandlerKey.from(required_string(object, "key")),
          kind: EffectKind.from_json(required(object, "kind")),
          outcome: read_outcome(required(object, "outcome")),
          events: object.optional("events", Crig::Streaming::Transcript),
          stream_origin: object.optional("stream_origin", Crig::Completion::Origin),
          parent: optional_unsigned(object, "parent").try { |raw| EffectId.from_raw(raw) },
          scope: object.string?("scope"),
        )
      end

      private def self.required(object : Crig::Completion::StoredObject, key : String) : String
        required = object.raw(key)
        raise Crig::ProviderError.response("An effect record requires #{key}") if required.nil?

        required
      end

      private def self.required_string(object : Crig::Completion::StoredObject, key : String) : String
        value = object.string?(key)
        raise Crig::ProviderError.response("An effect record requires #{key}") if value.nil?

        value
      end

      private def self.unsigned(object : Crig::Completion::StoredObject, key : String) : UInt64
        raw = required(object, key)
        raw.to_u64 || raise Crig::ProviderError.response("An effect record requires #{key} as an unsigned integer")
      end

      # The raw token of an optional unsigned field, or nil when absent or null.
      private def self.optional_unsigned(object : Crig::Completion::StoredObject, key : String) : UInt64?
        raw = object.raw(key)
        return if raw.nil? || raw == "null"

        raw.to_u64
      end

      # `{"Ok": …}` or `{"Err": …}`, and nothing else: an outcome tag this build
      # does not know is not an answer.
      private def self.read_outcome(document : String) : Outcome | Crig::ErrorReport
        object = Crig::Completion::StoredObject.new(JSON::PullParser.new(document))
        unless object.size == 1
          raise Crig::ProviderError.response("An effect record's outcome must be an object")
        end

        tag, payload = "", ""
        object.each do |name, raw|
          tag = name
          payload = raw
        end
        case tag
        when "Ok"  then Outcome.from_json(payload)
        when "Err" then Crig::ErrorReport.from_json(payload)
        else            raise Crig::ProviderError.response("Unknown outcome arm: #{tag.inspect}")
        end
      end
    end
  end
end
