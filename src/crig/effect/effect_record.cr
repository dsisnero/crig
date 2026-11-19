require "json"
require "./effect_id"
require "./effect_kind"
require "./handler_key"
require "./outcome"
require "../error_report"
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
          if parent = @parent
            json.field "parent", parent
          end
          if scope = @scope
            json.field "scope", scope
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h

        # `tool_output` must be present, and only its own key may be read this
        # way: `null` says "nothing published", an absent key says nothing.
        tool_output = value["tool_output"]?
        raise Crig::ProviderError.response("An effect record requires its tool_output field") if tool_output.nil?

        new(
          tool_output: tool_output.raw.nil? ? nil : Crig::Tool::ToolResultContext.from_json(tool_output.to_json),
          id: EffectId.from_raw(required(value, "id").as_i64.to_u64),
          key: HandlerKey.from(required(value, "key").as_s),
          kind: EffectKind.from_json(required(value, "kind").to_json),
          outcome: read_outcome(required(value, "outcome")),
          events: value["events"]?.try { |events| Crig::Streaming::Transcript.from_json(events.to_json) },
          parent: value["parent"]?.try { |parent| EffectId.from_raw(parent.as_i64.to_u64) },
          scope: value["scope"]?.try(&.as_s?),
        )
      end

      private def self.required(value : Hash(String, JSON::Any), key : String) : JSON::Any
        required = value[key]?
        raise Crig::ProviderError.response("An effect record requires #{key}") if required.nil?

        required
      end

      # `{"Ok": …}` or `{"Err": …}`, and nothing else: an outcome tag this build
      # does not know is not an answer.
      private def self.read_outcome(value : JSON::Any) : Outcome | Crig::ErrorReport
        object = value.as_h
        raise Crig::ProviderError.response("An effect record's outcome must be an object") unless object.size == 1

        tag, payload = object.first
        case tag
        when "Ok"  then Outcome.from_json(payload.to_json)
        when "Err" then Crig::ErrorReport.from_json(payload.to_json)
        else            raise Crig::ProviderError.response("Unknown outcome arm: #{tag.inspect}")
        end
      end
    end
  end
end
