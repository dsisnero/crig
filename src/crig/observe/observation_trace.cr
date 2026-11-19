require "json"
require "./observation"

module Crig
  module Observe
    # The serializable trace a sink produces: the analysis artifact (upstream
    # `observe::ObservationTrace`, #2502).
    struct ObservationTrace
      # The sink's declared session, when it has one (a run's scope, a trial id).
      # Lineage, not semantics.
      getter session : String?
      # The facts, in sequence.
      getter observations : Array(Observation)
      # Facts discarded because sink capacity was reached. Nonzero means the
      # trace is incomplete.
      getter dropped : UInt64
      # Whether the sink was told the session finished normally.
      getter? finalized : Bool

      def initialize(
        @observations : Array(Observation) = [] of Observation,
        @session : String? = nil,
        @dropped : UInt64 = 0_u64,
        @finalized : Bool = false,
      )
      end

      # Whether every fact the session produced is here.
      def complete? : Bool
        @dropped == 0
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          if session = @session
            json.field "session", session
          end
          json.field "observations" { json.array { @observations.each(&.to_json(json)) } }
          json.field "dropped", @dropped
          json.field "finalized", @finalized
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        new(
          (value["observations"]?.try(&.as_a?) || [] of JSON::Any).map do |entry|
            Observation.from_json(entry.to_json)
          end,
          session: value["session"]?.try(&.as_s?),
          dropped: value["dropped"]?.try(&.as_i64?).try(&.to_u64) || 0_u64,
          finalized: value["finalized"]?.try(&.as_bool?) || false,
        )
      end

      def ==(other : self) : Bool
        @session == other.session && @observations == other.observations &&
          @dropped == other.dropped && finalized? == other.finalized?
      end
    end
  end
end
