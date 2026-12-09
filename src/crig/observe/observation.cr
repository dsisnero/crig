require "json"
require "../completion/stored_object"
require "./subject"
require "./stage"
require "./emitter"
require "./action"

module Crig
  module Observe
    # One observed fact (upstream `observe::Observation`, #2502).
    struct Observation
      # The sink-assigned sequence position in observation order.
      property seq : UInt64
      # What the fact is about.
      getter subject : Subject
      # Where in the pipeline it was seen.
      getter stage : Stage
      # Who owns the decision or the observation.
      getter emitter : Emitter
      # The fact.
      getter action : Action
      # When, as a host-owned monotonic duration: a measurement, never a
      # semantic field. Nil when the sink has no clock.
      property at : Time::Span?

      def initialize(
        @subject : Subject,
        @stage : Stage,
        @emitter : Emitter,
        @action : Action,
        @seq : UInt64 = 0_u64,
        @at : Time::Span? = nil,
      )
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "seq", @seq
          json.field "subject" { @subject.to_json(json) }
          json.field "stage" { @stage.to_json(json) }
          json.field "emitter" { @emitter.to_json(json) }
          json.field "action" { @action.to_json(json) }
          if at = @at
            # A duration on the wire, as upstream's `Duration` serializes.
            json.field "at" do
              json.object do
                json.field "secs", at.total_seconds.to_i64
                json.field "nanos", at.nanoseconds
              end
            end
          end
        end
      end

      # Each field is read from its own token (`StoredObject`), so an action's
      # adapter fact keeps a full-width usage count and `seq` reads whole.
      def self.new(pull : JSON::PullParser) : self
        object = Crig::Completion::StoredObject.new(pull)
        new(
          Subject.from_json(required(object, "subject")),
          Stage.from_json(required(object, "stage")),
          Emitter.from_json(required(object, "emitter")),
          Action.from_json(required(object, "action")),
          seq: required_unsigned(object, "seq"),
          at: read_at(object),
        )
      end

      private def self.required(object : Crig::Completion::StoredObject, key : String) : String
        found = object.raw(key)
        raise Crig::ProviderError.response("An observation requires #{key}") if found.nil?

        found
      end

      private def self.required_unsigned(object : Crig::Completion::StoredObject, key : String) : UInt64
        value = required(object, key).to_u64?
        raise Crig::ProviderError.response("An observation requires #{key} as an unsigned integer") if value.nil?

        value
      end

      # The elapsed time since the run began, when the record states one.
      private def self.read_at(object : Crig::Completion::StoredObject) : Time::Span?
        raw = object.raw("at")
        return if raw.nil? || raw == "null"

        duration = Crig::Completion::StoredObject.new(JSON::PullParser.new(raw))
        Time::Span.new(
          seconds: duration.raw("secs").try(&.to_i64?) || 0_i64,
          nanoseconds: duration.raw("nanos").try(&.to_i32?) || 0,
        )
      end

      def ==(other : self) : Bool
        @seq == other.seq && @subject == other.subject && @stage == other.stage &&
          @emitter == other.emitter && @action == other.action && @at == other.at
      end

      def hash(hasher)
        {@seq, @subject, @stage, @emitter, @action, @at}.hash(hasher)
      end
    end
  end
end
