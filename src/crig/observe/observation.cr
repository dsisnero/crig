require "json"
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

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        new(
          Subject.from_json(required(value, "subject").to_json),
          Stage.from_json(required(value, "stage").to_json),
          Emitter.from_json(required(value, "emitter").to_json),
          Action.from_json(required(value, "action").to_json),
          seq: required(value, "seq").as_i64.to_u64,
          at: value["at"]?.try do |entry|
            Time::Span.new(
              seconds: entry["secs"].as_i64,
              nanoseconds: entry["nanos"].as_i,
            )
          end,
        )
      end

      private def self.required(value : Hash(String, JSON::Any), key : String) : JSON::Any
        found = value[key]?
        raise Crig::ProviderError.response("An observation requires #{key}") if found.nil?

        found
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
